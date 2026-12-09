import ExpoModulesCore
import Intents
import UIKit

/// Registers PushKit at launch — before JS loads — so VoIP pushes that wake a
/// terminated app are reported to CallKit in time.
public class ExpoCallKitAppDelegate: ExpoAppDelegateSubscriber {
  public func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
  ) -> Bool {
    ExpoCallManager.shared.registerForPushes()
    return true
  }

  /// Default calling app (iOS 18.2+), Contacts and Siri: call requests arrive
  /// as a user activity carrying an INStartCallIntent. The handle is passed to
  /// JS unchanged as a `dialRequest` event.
  public func application(
    _ application: UIApplication,
    continue userActivity: NSUserActivity,
    restorationHandler: @escaping ([UIUserActivityRestoring]?) -> Void
  ) -> Bool {
    var handle: String?
    if let intent = userActivity.interaction?.intent as? INStartCallIntent {
      handle = intent.contacts?.first?.personHandle?.value
    }
    guard let value = handle, !value.isEmpty else { return false }
    ExpoCallManager.shared.reportStartCallRequest(handle: value)
    return true
  }

  public func application(_ application: UIApplication, didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data) {
    ExpoCallManager.shared.setAPNsToken(deviceToken)
  }

  /// Background push `{ "type": "call_ended", "call_id", "state"? }`: dismiss
  /// the CallKit UI even if JS is not running.
  public func application(
    _ application: UIApplication,
    didReceiveRemoteNotification userInfo: [AnyHashable: Any],
    fetchCompletionHandler completionHandler: @escaping (UIBackgroundFetchResult) -> Void
  ) {
    guard userInfo["type"] as? String == "call_ended", let callId = userInfo["call_id"] as? String else {
      completionHandler(.noData)
      return
    }
    let state = userInfo["state"] as? String
    DispatchQueue.main.async {
      ExpoCallManager.shared.handleEndedPush(callId: callId, state: state)
      completionHandler(.newData)
    }
  }
}
