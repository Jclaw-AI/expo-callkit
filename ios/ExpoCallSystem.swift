import AVFAudio
import CallKit
import Foundation
import UIKit

/// The OS call integration behind ExpoCallManager. The manager keeps the
/// call-id bookkeeping, JS events and PushKit; a system only talks to the OS.
/// Today there is one implementation (CallKit); the protocol leaves room for
/// others (e.g. LiveCommunicationKit) without touching the manager.
struct ExpoCallHandle {
  /// E.164 → a phone-number handle (iOS shows the contact name / number).
  let isPhoneNumber: Bool
  let value: String
  /// Shown name; nil lets iOS show the contact / number.
  let displayName: String?
}

/// Callbacks from the OS (user actions on the system call UI).
protocol ExpoCallSystemHost: AnyObject {
  func systemKnows(_ uuid: UUID) -> Bool
  func systemDidStart(_ uuid: UUID)
  /// False when the call is unknown (the action fails).
  func systemDidAnswer(_ uuid: UUID) -> Bool
  func systemDidEnd(_ uuid: UUID)
  func systemDidMute(_ uuid: UUID, muted: Bool)
  func systemDidHold(_ uuid: UUID, onHold: Bool)
  func systemDidReset()
  func systemAudio(activated: Bool, session: AVAudioSession)
  func systemAudioError(_ error: Error)
}

protocol ExpoCallSystem: AnyObject {
  /// Whether the OS presents the call (false → JS shows its own screens).
  var hostsSystemUI: Bool { get }
  func reportIncoming(uuid: UUID, handle: ExpoCallHandle, done: @escaping (Error?) -> Void)
  /// An unexpected VoIP push: report something and end it at once (iOS rule).
  func reportPlaceholderAndEnd(done: @escaping () -> Void)
  func startOutgoing(uuid: UUID, handle: ExpoCallHandle, done: @escaping (Error?) -> Void)
  func reportConnecting(uuid: UUID)
  func reportConnected(uuid: UUID)
  /// reason: failed | unanswered | answeredElsewhere | declinedElsewhere | remoteEnded
  func reportEnded(uuid: UUID, reason: String)
  func requestEnd(uuid: UUID, done: @escaping (Error?) -> Void)
  func requestAnswer(uuid: UUID, done: @escaping (Error?) -> Void)
  func requestMuted(uuid: UUID, muted: Bool, done: @escaping (Error?) -> Void)
  func requestHeld(uuid: UUID, onHold: Bool, done: @escaping (Error?) -> Void)
}

enum ExpoCallSystems {
  /// playAndRecord / voiceChat; the OS activates the session.
  static func configureAudioSession(host: ExpoCallSystemHost?) {
    let session = AVAudioSession.sharedInstance()
    do {
      try session.setCategory(.playAndRecord, mode: .voiceChat, options: [.allowBluetoothHFP, .allowBluetoothA2DP])
    } catch {
      host?.systemAudioError(error)
    }
  }
}

/// Settings written to Info.plist by the config plugin (app.plugin.js).
enum ExpoCallKitSettings {
  private static var info: [String: Any] { Bundle.main.infoDictionary ?? [:] }

  /// Name shown for calls without a caller name (defaults to the app name).
  static var appName: String {
    (info["CFBundleDisplayName"] as? String) ?? (info["CFBundleName"] as? String) ?? "Call"
  }

  static var includesCallsInRecents: Bool {
    (info["ExpoCallKitIncludesCallsInRecents"] as? Bool) ?? true
  }

  /// Monochrome PNG shown as the app button on the CallKit screen.
  static var iconTemplate: Data? {
    guard let name = info["ExpoCallKitIconTemplate"] as? String, !name.isEmpty,
          let image = UIImage(named: name) else { return nil }
    return image.pngData()
  }

  /// Sound file in the app bundle used as the CallKit ringtone.
  static var ringtoneSound: String? {
    guard let name = info["ExpoCallKitRingtone"] as? String, !name.isEmpty else { return nil }
    return name
  }
}

// MARK: - CallKit

final class ExpoCallKitSystem: NSObject, ExpoCallSystem, CXProviderDelegate {
  var hostsSystemUI: Bool {
    #if targetEnvironment(simulator)
      return false
    #else
      return true
    #endif
  }
  private weak var host: ExpoCallSystemHost?
  private let provider: CXProvider
  private let controller = CXCallController()

  init(host: ExpoCallSystemHost) {
    self.host = host
    let config = CXProviderConfiguration()
    config.supportsVideo = false
    config.maximumCallGroups = 1
    config.maximumCallsPerCallGroup = 1
    config.supportedHandleTypes = [.generic, .phoneNumber]
    config.includesCallsInRecents = ExpoCallKitSettings.includesCallsInRecents
    config.iconTemplateImageData = ExpoCallKitSettings.iconTemplate
    config.ringtoneSound = ExpoCallKitSettings.ringtoneSound
    provider = CXProvider(configuration: config)
    super.init()
    provider.setDelegate(self, queue: nil)
  }

  private static func cxHandle(_ h: ExpoCallHandle) -> CXHandle {
    h.isPhoneNumber ? CXHandle(type: .phoneNumber, value: h.value) : CXHandle(type: .generic, value: h.value)
  }

  func reportIncoming(uuid: UUID, handle: ExpoCallHandle, done: @escaping (Error?) -> Void) {
    let update = CXCallUpdate()
    update.remoteHandle = ExpoCallKitSystem.cxHandle(handle)
    update.localizedCallerName = handle.displayName
    update.hasVideo = false
    update.supportsHolding = true
    update.supportsGrouping = false
    update.supportsUngrouping = false
    update.supportsDTMF = false
    provider.reportNewIncomingCall(with: uuid, update: update, completion: done)
  }

  func reportPlaceholderAndEnd(done: @escaping () -> Void) {
    let placeholder = UUID()
    let update = CXCallUpdate()
    update.remoteHandle = CXHandle(type: .generic, value: ExpoCallKitSettings.appName)
    update.localizedCallerName = ExpoCallKitSettings.appName
    provider.reportNewIncomingCall(with: placeholder, update: update) { [weak self] _ in
      self?.provider.reportCall(with: placeholder, endedAt: nil, reason: .remoteEnded)
      done()
    }
  }

  func startOutgoing(uuid: UUID, handle: ExpoCallHandle, done: @escaping (Error?) -> Void) {
    let cxHandle = ExpoCallKitSystem.cxHandle(handle)
    let action = CXStartCallAction(call: uuid, handle: cxHandle)
    action.contactIdentifier = handle.displayName ?? ""
    action.isVideo = false
    controller.request(CXTransaction(action: action)) { [weak self] error in
      DispatchQueue.main.async {
        guard let self = self else { return done(error) }
        if let error = error { return done(error) }
        let update = CXCallUpdate()
        update.remoteHandle = cxHandle
        update.localizedCallerName = handle.displayName
        update.hasVideo = false
        update.supportsHolding = true
        update.supportsDTMF = false
        self.provider.reportCall(with: uuid, updated: update)
        done(nil)
      }
    }
  }

  func reportConnecting(uuid: UUID) {
    provider.reportOutgoingCall(with: uuid, startedConnectingAt: nil)
  }

  func reportConnected(uuid: UUID) {
    provider.reportOutgoingCall(with: uuid, connectedAt: nil)
  }

  func reportEnded(uuid: UUID, reason: String) {
    let cxReason: CXCallEndedReason
    switch reason {
    case "failed": cxReason = .failed
    case "unanswered": cxReason = .unanswered
    case "answeredElsewhere": cxReason = .answeredElsewhere
    case "declinedElsewhere": cxReason = .declinedElsewhere
    default: cxReason = .remoteEnded
    }
    provider.reportCall(with: uuid, endedAt: nil, reason: cxReason)
  }

  private func request(_ action: CXAction, done: @escaping (Error?) -> Void) {
    controller.request(CXTransaction(action: action)) { error in
      DispatchQueue.main.async { done(error) }
    }
  }

  func requestEnd(uuid: UUID, done: @escaping (Error?) -> Void) { request(CXEndCallAction(call: uuid), done: done) }
  func requestAnswer(uuid: UUID, done: @escaping (Error?) -> Void) { request(CXAnswerCallAction(call: uuid), done: done) }
  func requestMuted(uuid: UUID, muted: Bool, done: @escaping (Error?) -> Void) {
    request(CXSetMutedCallAction(call: uuid, muted: muted), done: done)
  }
  func requestHeld(uuid: UUID, onHold: Bool, done: @escaping (Error?) -> Void) {
    request(CXSetHeldCallAction(call: uuid, onHold: onHold), done: done)
  }

  // MARK: CXProviderDelegate

  func providerDidReset(_ provider: CXProvider) { host?.systemDidReset() }

  func provider(_ provider: CXProvider, perform action: CXStartCallAction) {
    ExpoCallSystems.configureAudioSession(host: host)
    provider.reportOutgoingCall(with: action.callUUID, startedConnectingAt: nil)
    action.fulfill()
    host?.systemDidStart(action.callUUID)
  }

  func provider(_ provider: CXProvider, perform action: CXAnswerCallAction) {
    guard host?.systemKnows(action.callUUID) == true else {
      action.fail()
      return
    }
    // Configure (not activate) the session; CallKit activates it and calls
    // didActivate. Fulfil immediately: JS may still be starting after a
    // cold VoIP launch and will pick the queued `answer` event up.
    ExpoCallSystems.configureAudioSession(host: host)
    _ = host?.systemDidAnswer(action.callUUID)
    action.fulfill()
  }

  func provider(_ provider: CXProvider, perform action: CXEndCallAction) {
    host?.systemDidEnd(action.callUUID)
    action.fulfill()
  }

  func provider(_ provider: CXProvider, perform action: CXSetMutedCallAction) {
    host?.systemDidMute(action.callUUID, muted: action.isMuted)
    action.fulfill()
  }

  func provider(_ provider: CXProvider, perform action: CXSetHeldCallAction) {
    host?.systemDidHold(action.callUUID, onHold: action.isOnHold)
    action.fulfill()
  }

  func provider(_ provider: CXProvider, timedOutPerforming action: CXAction) {
    action.fulfill()
  }

  func provider(_ provider: CXProvider, didActivate audioSession: AVAudioSession) {
    host?.systemAudio(activated: true, session: audioSession)
  }

  func provider(_ provider: CXProvider, didDeactivate audioSession: AVAudioSession) {
    host?.systemAudio(activated: false, session: audioSession)
  }
}
