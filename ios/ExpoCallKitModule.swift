import AVFAudio
import ExpoModulesCore
import UIKit

public class ExpoCallKitModule: Module {
  private var routeObserver: NSObjectProtocol?

  /// kind: receiver | speaker | bluetooth | headset | car | airplay | other; name: port name.
  static func currentRoute() -> [String: String] {
    guard let port = AVAudioSession.sharedInstance().currentRoute.outputs.first else {
      return ["kind": "receiver", "name": ""]
    }
    let kind: String
    switch port.portType {
    case .builtInReceiver: kind = "receiver"
    case .builtInSpeaker: kind = "speaker"
    case .bluetoothHFP, .bluetoothA2DP, .bluetoothLE: kind = "bluetooth"
    case .headphones, .usbAudio, .lineOut: kind = "headset"
    case .carAudio: kind = "car"
    case .airPlay: kind = "airplay"
    default: kind = "other"
    }
    return ["kind": kind, "name": port.portName]
  }

  public func definition() -> ModuleDefinition {
    Name("ExpoCallKit")

    Events("onCallKitEvent", "onAudioRoute")

    // Current output route, re-sent on every AVAudioSession route change
    // (speaker toggle, Bluetooth / wired headset connect or disconnect).
    OnStartObserving("onAudioRoute") { [weak self] in
      guard let self = self else { return }
      self.routeObserver = NotificationCenter.default.addObserver(
        forName: AVAudioSession.routeChangeNotification, object: nil, queue: .main
      ) { [weak self] _ in
        self?.sendEvent("onAudioRoute", ExpoCallKitModule.currentRoute())
      }
    }

    OnStopObserving("onAudioRoute") { [weak self] in
      if let observer = self?.routeObserver { NotificationCenter.default.removeObserver(observer) }
      self?.routeObserver = nil
    }

    OnStartObserving("onCallKitEvent") { [weak self] in
      DispatchQueue.main.async {
        ExpoCallManager.shared.sink = { body in
          self?.sendEvent("onCallKitEvent", body)
        }
      }
    }

    OnStopObserving("onCallKitEvent") {
      DispatchQueue.main.async { ExpoCallManager.shared.sink = nil }
    }

    OnDestroy {
      DispatchQueue.main.async { ExpoCallManager.shared.sink = nil }
    }

    Function("isSupported") { true }

    /// False on the iOS Simulator (no in-call UI host: CallKit calls get
    /// disconnected there). JS then drives calls with its own UI.
    Function("hostsSystemCallUI") { () -> Bool in
      ExpoCallManager.shared.system.hostsSystemUI
    }

    Function("audioRoute") { () -> [String: String] in
      ExpoCallKitModule.currentRoute()
    }

    /// Screen off near the ear while the in-app call screen uses the receiver.
    Function("setProximityMonitoring") { (enabled: Bool) in
      DispatchQueue.main.async { UIDevice.current.isProximityMonitoringEnabled = enabled }
    }

    /// Native, background-task timer (works with the phone locked).
    Function("scheduleTestIncomingCall") { (delay: Double, callerName: String) in
      DispatchQueue.main.async { ExpoCallManager.shared.scheduleTestIncoming(delay: delay, callerName: callerName) }
    }

    AsyncFunction("getVoipToken") { () -> String? in
      ExpoCallManager.shared.voipToken
    }.runOnQueue(.main)

    AsyncFunction("getApnsToken") { () -> String? in
      ExpoCallManager.shared.apnsToken
    }.runOnQueue(.main)

    /// Events queued before JS subscribed (cold VoIP launch).
    AsyncFunction("getPendingEvents") { () -> [[String: Any]] in
      ExpoCallManager.shared.drainPending()
    }.runOnQueue(.main)

    AsyncFunction("activeCallIds") { () -> [String] in
      ExpoCallManager.shared.activeCallIds()
    }.runOnQueue(.main)

    AsyncFunction("reportIncomingCall") { (callId: String, callerId: String, callerName: String, callerPhone: String?, promise: Promise) in
      ExpoCallManager.shared.reportIncoming(
        callId: callId, callerId: callerId, callerName: callerName,
        callerPhone: callerPhone ?? "", fromPush: false
      ) { error in
        if let error = error {
          promise.reject("E_CALLKIT_INCOMING", (error as NSError).localizedDescription)
        } else {
          promise.resolve(true)
        }
      }
    }.runOnQueue(.main)

    AsyncFunction("startOutgoingCall") { (callId: String, handle: String, displayName: String, promise: Promise) in
      ExpoCallManager.shared.startOutgoing(callId: callId, handle: handle, displayName: displayName) { error in
        if let error = error {
          promise.reject("E_CALLKIT_START", (error as NSError).localizedDescription)
        } else {
          promise.resolve(nil)
        }
      }
    }.runOnQueue(.main)

    AsyncFunction("reportOutgoingConnecting") { (callId: String) in
      ExpoCallManager.shared.reportOutgoingConnecting(callId: callId)
    }.runOnQueue(.main)

    AsyncFunction("reportConnected") { (callId: String) in
      ExpoCallManager.shared.reportConnected(callId: callId)
    }.runOnQueue(.main)

    AsyncFunction("reportEnded") { (callId: String, reason: String) in
      ExpoCallManager.shared.reportEnded(callId: callId, reason: reason)
    }.runOnQueue(.main)

    AsyncFunction("endCall") { (callId: String, promise: Promise) in
      ExpoCallManager.shared.requestEnd(callId: callId) { error in
        if let error = error {
          promise.reject("E_CALLKIT_END", (error as NSError).localizedDescription)
        } else {
          promise.resolve(nil)
        }
      }
    }.runOnQueue(.main)

    AsyncFunction("answerCall") { (callId: String, promise: Promise) in
      ExpoCallManager.shared.requestAnswer(callId: callId) { error in
        if let error = error {
          promise.reject("E_CALLKIT_ANSWER", (error as NSError).localizedDescription)
        } else {
          promise.resolve(nil)
        }
      }
    }.runOnQueue(.main)

    AsyncFunction("setMuted") { (callId: String, muted: Bool, promise: Promise) in
      ExpoCallManager.shared.requestMuted(callId: callId, muted: muted) { error in
        if let error = error {
          promise.reject("E_CALLKIT_MUTE", (error as NSError).localizedDescription)
        } else {
          promise.resolve(nil)
        }
      }
    }.runOnQueue(.main)

    AsyncFunction("setHeld") { (callId: String, onHold: Bool, promise: Promise) in
      ExpoCallManager.shared.requestHeld(callId: callId, onHold: onHold) { error in
        if let error = error {
          promise.reject("E_CALLKIT_HOLD", (error as NSError).localizedDescription)
        } else {
          promise.resolve(nil)
        }
      }
    }.runOnQueue(.main)
  }
}
