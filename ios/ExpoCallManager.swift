import AVFAudio
import Foundation
import PushKit
import UIKit

/// Owns CallKit + PushKit for the whole process. Lives outside the Expo module
/// because VoIP pushes can arrive before React Native (and the module) exist:
/// iOS requires every VoIP push to be reported to CallKit before the push
/// completion handler returns, or the app is terminated and eventually stops
/// receiving VoIP pushes.
///
/// Events raised while JS is not listening are queued (bounded) and delivered
/// when JS subscribes, or read with `getPendingEvents()`.
///
/// Never logs phone numbers, names or tokens.
final class ExpoCallManager: NSObject, PKPushRegistryDelegate, ExpoCallSystemHost {
  static let shared = ExpoCallManager()

  typealias EventSink = (_ body: [String: Any]) -> Void

  private(set) lazy var system: ExpoCallSystem = ExpoCallKitSystem(host: self)
  private var registry: PKPushRegistry?

  private(set) var voipToken: String?
  private(set) var apnsToken: String?

  /// Set while JS has an active listener; otherwise events are queued.
  var sink: EventSink? {
    didSet { flush() }
  }
  private var pending: [[String: Any]] = []

  private var uuidByCall: [String: UUID] = [:]
  private var callByUUID: [UUID: String] = [:]
  private var outgoing: Set<UUID> = []
  private var answered: Set<UUID> = []
  /// Calls that ended before (or while) their push arrived; bounded.
  private var endedCalls: [String] = []

  private override init() {
    super.init()
  }

  // MARK: - Events

  private func emit(_ type: String, _ body: [String: Any] = [:]) {
    var event = body
    event["type"] = type
    if let sink = sink {
      sink(event)
    } else {
      pending.append(event)
      if pending.count > 64 { pending.removeFirst(pending.count - 64) }
    }
  }

  private func flush() {
    guard let sink = sink, !pending.isEmpty else { return }
    let queued = pending
    pending.removeAll()
    queued.forEach(sink)
  }

  /// A call request from the system (Contacts, Siri, `tel:` handling when the
  /// app is the default calling app). JS normalizes the handle and dials.
  func reportStartCallRequest(handle: String) {
    emit("dialRequest", ["handle": handle])
  }

  func drainPending() -> [[String: Any]] {
    let queued = pending
    pending.removeAll()
    return queued
  }

  // MARK: - Registration

  private var registered = false
  func registerForPushes() {
    guard !registered else { return }
    registered = true
    if (Bundle.main.infoDictionary?["ExpoCallKitVoIPPush"] as? Bool) != false {
      let registry = PKPushRegistry(queue: .main)
      registry.delegate = self
      registry.desiredPushTypes = [.voIP]
      self.registry = registry
    }
    // Regular APNs token, used for background `call_ended` pushes. No user
    // permission prompt is involved for silent notifications.
    DispatchQueue.main.async {
      UIApplication.shared.registerForRemoteNotifications()
    }
  }

  func setAPNsToken(_ data: Data) {
    let token = data.map { String(format: "%02x", $0) }.joined()
    guard token != apnsToken else { return }
    apnsToken = token
    emit("apnsToken", ["token": token])
  }

  // MARK: - PKPushRegistryDelegate

  func pushRegistry(_ registry: PKPushRegistry, didUpdate pushCredentials: PKPushCredentials, for type: PKPushType) {
    guard type == .voIP else { return }
    let token = pushCredentials.token.map { String(format: "%02x", $0) }.joined()
    voipToken = token
    emit("voipToken", ["token": token])
  }

  func pushRegistry(_ registry: PKPushRegistry, didInvalidatePushTokenFor type: PKPushType) {
    guard type == .voIP else { return }
    voipToken = nil
    emit("voipToken", ["token": NSNull()])
  }

  /// VoIP push payload (top level or under "data"):
  /// `{ "type": "incoming_call", "call_id", "caller_id"?, "caller_name"?, "caller_phone"? }`.
  /// Any other VoIP push for a known call ends it; anything else is reported
  /// as a placeholder call and ended at once, as iOS requires.
  func pushRegistry(
    _ registry: PKPushRegistry,
    didReceiveIncomingPushWith payload: PKPushPayload,
    for type: PKPushType,
    completion: @escaping () -> Void
  ) {
    guard type == .voIP else {
      completion()
      return
    }
    var data = payload.dictionaryPayload as? [String: Any] ?? [:]
    if let nested = data["data"] as? [String: Any] { data.merge(nested) { current, _ in current } }
    let kind = data["type"] as? String
    let callId = (data["call_id"] as? String) ?? ""
    let callerId = (data["caller_id"] as? String) ?? ""
    let callerName = (data["caller_name"] as? String) ?? ""
    let callerPhone = (data["caller_phone"] as? String) ?? ""

    if kind == "incoming_call", !callId.isEmpty, !endedCalls.contains(callId) {
      reportIncoming(
        callId: callId, callerId: callerId, callerName: callerName,
        callerPhone: callerPhone, fromPush: true
      ) { _ in
        completion()
      }
      return
    }
    if !callId.isEmpty, uuidByCall[callId] != nil {
      handleEndedPush(callId: callId, state: data["state"] as? String)
      completion()
      return
    }
    system.reportPlaceholderAndEnd(done: completion)
  }

  /// A synthetic incoming call after `delay` seconds, scheduled natively under
  /// a background task so it also fires with the phone locked (a JS timer is
  /// suspended then). For trying the system UI without a push server.
  func scheduleTestIncoming(delay: Double, callerName: String) {
    let app = UIApplication.shared
    var task: UIBackgroundTaskIdentifier = .invalid
    task = app.beginBackgroundTask(withName: "expo-callkit.testIncoming") {
      app.endBackgroundTask(task)
      task = .invalid
    }
    let callId = "test-" + String(Int(Date().timeIntervalSince1970), radix: 36)
    DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
      guard let self = self else { return }
      self.reportIncoming(callId: callId, callerId: "test-caller", callerName: callerName, fromPush: false) { _ in
        if task != .invalid {
          app.endBackgroundTask(task)
          task = .invalid
        }
      }
    }
  }

  // MARK: - Commands from JS / app delegate

  func reportIncoming(
    callId: String,
    callerId: String,
    callerName: String,
    callerPhone: String = "",
    fromPush: Bool,
    done: @escaping (Error?) -> Void
  ) {
    if uuidByCall[callId] != nil {
      // Duplicate push for a call CallKit already knows about.
      done(nil)
      return
    }
    let uuid = UUID()
    remember(callId, uuid)
    let fallback = ExpoCallKitSettings.appName
    let handle: ExpoCallHandle
    if ExpoCallManager.isPhoneNumber(callerPhone) {
      // A phone-number handle lets iOS show the device contact name, else the
      // formatted number, like a normal call.
      handle = ExpoCallHandle(isPhoneNumber: true, value: callerPhone, displayName: nil)
    } else {
      handle = ExpoCallHandle(
        isPhoneNumber: false, value: callerId.isEmpty ? fallback : callerId,
        displayName: callerName.isEmpty ? fallback : callerName
      )
    }
    system.reportIncoming(uuid: uuid, handle: handle) { [weak self] error in
      guard let self = self else { return done(error) }
      if let error = error {
        // e.g. Do Not Disturb / blocked / already exists. Tell JS so it can
        // decline or ignore; the system shows nothing.
        self.forget(uuid)
        self.emit("incomingFailed", ["callId": callId, "error": (error as NSError).code])
      } else {
        self.emit("incoming", [
          "callId": callId,
          "callerId": callerId,
          "callerName": callerName,
          "callerPhone": callerPhone,
          "fromPush": fromPush,
        ])
      }
      done(error)
    }
  }

  static func isPhoneNumber(_ value: String) -> Bool {
    value.range(of: "^\\+[0-9]{8,15}$", options: .regularExpression) != nil
  }

  func startOutgoing(callId: String, handle: String, displayName: String, done: @escaping (Error?) -> Void) {
    if uuidByCall[callId] != nil { return done(nil) }
    let uuid = UUID()
    remember(callId, uuid)
    outgoing.insert(uuid)
    let target = ExpoCallHandle(
      isPhoneNumber: ExpoCallManager.isPhoneNumber(handle),
      value: handle.isEmpty ? ExpoCallKitSettings.appName : handle,
      displayName: displayName.isEmpty ? nil : displayName
    )
    system.startOutgoing(uuid: uuid, handle: target) { [weak self] error in
      if error != nil { self?.forget(uuid) }
      done(error)
    }
  }

  func reportOutgoingConnecting(callId: String) {
    guard let uuid = uuidByCall[callId], outgoing.contains(uuid) else { return }
    system.reportConnecting(uuid: uuid)
  }

  func reportConnected(callId: String) {
    guard let uuid = uuidByCall[callId], outgoing.contains(uuid) else { return }
    system.reportConnected(uuid: uuid)
  }

  /// Call ended by the server/peer (not by a local CallKit action).
  func reportEnded(callId: String, reason: String) {
    rememberEnded(callId)
    guard let uuid = uuidByCall[callId] else { return }
    system.reportEnded(uuid: uuid, reason: reason)
    forget(uuid)
    emit("ended", ["callId": callId, "reason": reason])
  }

  /// `call_ended` push (`state` = the call's new server state). When a server
  /// sends it to all of the callee's devices once the call is answered
  /// ("active"), the device that answered keeps its call; the others end it
  /// as answered elsewhere.
  func handleEndedPush(callId: String, state: String?) {
    if state == "active", let uuid = uuidByCall[callId], answered.contains(uuid) {
      emit("endedPushIgnored", ["callId": callId])
      return
    }
    let reason: String
    switch state {
    case "active": reason = "answeredElsewhere"
    case "rejected": reason = "declinedElsewhere"
    case "missed": reason = "unanswered"
    default: reason = "remoteEnded"
    }
    reportEnded(callId: callId, reason: reason)
  }

  /// Local hang-up from the in-app UI: goes through the system so its UI
  /// and Recents stay in sync. The resulting end action emits `end`.
  func requestEnd(callId: String, done: @escaping (Error?) -> Void) {
    guard let uuid = uuidByCall[callId] else { return done(nil) }
    system.requestEnd(uuid: uuid, done: done)
  }

  /// In-app "answer" button: route through the system so its UI, audio
  /// session activation and Recents stay consistent. Emits `answer`.
  func requestAnswer(callId: String, done: @escaping (Error?) -> Void) {
    guard let uuid = uuidByCall[callId] else { return done(NSError(domain: "ExpoCallKit", code: 404)) }
    system.requestAnswer(uuid: uuid, done: done)
  }

  func requestMuted(callId: String, muted: Bool, done: @escaping (Error?) -> Void) {
    guard let uuid = uuidByCall[callId] else { return done(nil) }
    system.requestMuted(uuid: uuid, muted: muted, done: done)
  }

  func requestHeld(callId: String, onHold: Bool, done: @escaping (Error?) -> Void) {
    guard let uuid = uuidByCall[callId] else { return done(nil) }
    system.requestHeld(uuid: uuid, onHold: onHold, done: done)
  }

  func activeCallIds() -> [String] {
    Array(uuidByCall.keys)
  }

  // MARK: - ExpoCallSystemHost (user actions on the system call UI)

  func systemKnows(_ uuid: UUID) -> Bool { callByUUID[uuid] != nil }

  func systemDidReset() {
    let ids = Array(uuidByCall.keys)
    uuidByCall.removeAll()
    callByUUID.removeAll()
    outgoing.removeAll()
    answered.removeAll()
    emit("reset", ["callIds": ids])
  }

  func systemDidStart(_ uuid: UUID) {
    if let callId = callByUUID[uuid] { emit("start", ["callId": callId]) }
  }

  func systemDidAnswer(_ uuid: UUID) -> Bool {
    guard let callId = callByUUID[uuid] else { return false }
    answered.insert(uuid)
    emit("answer", ["callId": callId])
    return true
  }

  func systemDidEnd(_ uuid: UUID) {
    guard let callId = callByUUID[uuid] else { return }
    let wasOutgoing = outgoing.contains(uuid)
    let wasAnswered = answered.contains(uuid)
    rememberEnded(callId)
    forget(uuid)
    emit("end", ["callId": callId, "outgoing": wasOutgoing, "answered": wasAnswered])
  }

  func systemDidMute(_ uuid: UUID, muted: Bool) {
    if let callId = callByUUID[uuid] { emit("mute", ["callId": callId, "muted": muted]) }
  }

  func systemDidHold(_ uuid: UUID, onHold: Bool) {
    if let callId = callByUUID[uuid] { emit("hold", ["callId": callId, "onHold": onHold]) }
  }

  func systemAudio(activated: Bool, session: AVAudioSession) {
    // WebRTC must be told the system activated the session. Done natively so
    // it also works while JS is still booting after a cold VoIP launch;
    // resolved at runtime, so there is no pod dependency on WebRTC.
    notifyWebRTC(selector: activated ? "audioSessionDidActivate:" : "audioSessionDidDeactivate:", session: session)
    emit(activated ? "audioActivated" : "audioDeactivated")
  }

  func systemAudioError(_ error: Error) {
    emit("audioError", ["code": (error as NSError).code])
  }

  // MARK: - Helpers

  /// LiveKit's WebRTC build (LKRTCAudioSession) and the standard WebRTC build
  /// used by react-native-webrtc (RTCAudioSession), whichever is linked.
  private func notifyWebRTC(selector name: String, session: AVAudioSession) {
    for className in ["LKRTCAudioSession", "RTCAudioSession"] {
      guard let cls = NSClassFromString(className) as? NSObject.Type else { continue }
      let sharedSelector = NSSelectorFromString("sharedInstance")
      guard cls.responds(to: sharedSelector),
            let shared = cls.perform(sharedSelector)?.takeUnretainedValue() as? NSObject
      else { continue }
      let selector = NSSelectorFromString(name)
      if shared.responds(to: selector) { _ = shared.perform(selector, with: session) }
    }
  }

  private func remember(_ callId: String, _ uuid: UUID) {
    uuidByCall[callId] = uuid
    callByUUID[uuid] = callId
  }

  private func forget(_ uuid: UUID) {
    if let callId = callByUUID.removeValue(forKey: uuid) { uuidByCall.removeValue(forKey: callId) }
    outgoing.remove(uuid)
    answered.remove(uuid)
  }

  private func rememberEnded(_ callId: String) {
    endedCalls.append(callId)
    if endedCalls.count > 32 { endedCalls.removeFirst(endedCalls.count - 32) }
  }
}
