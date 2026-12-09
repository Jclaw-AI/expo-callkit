import type { AudioRoute, CallKitEvent, EndReason } from "./ExpoCallKit.types";
import native, { type ExpoCallKitNativeModule } from "./ExpoCallKitModule";

/** Returned by the listener functions; call `.remove()` to unsubscribe. */
export type EventSubscription = ReturnType<ExpoCallKitNativeModule["addListener"]>;

export type { AudioRoute, CallKitEvent, EndReason } from "./ExpoCallKit.types";
export { CallTones } from "./tones";
export type { CallToneName } from "./tones";

/** The raw native module, or null where it is not linked (web, Expo Go). */
export const NativeCallKit: ExpoCallKitNativeModule | null = native;

function required() {
  if (!native) throw new Error("expo-callkit: native module not linked. Use a development build (not Expo Go).");
  return native;
}

export type IncomingCall = {
  /** Your call id. Every later call (answer, end, ...) uses it. */
  callId: string;
  /** Shown name. Ignored when `callerPhone` is set (iOS shows the contact / number). */
  callerName?: string;
  /** Stable id of the caller in your app (iOS generic CallKit handle). */
  callerId?: string;
  /** E.164 number, e.g. "+15555550100". iOS shows the device contact name for it. */
  callerPhone?: string;
};

export type OutgoingCall = {
  callId: string;
  /** E.164 number or any id of the callee. */
  handle: string;
  displayName?: string;
};

export const CallKit = {
  /** True when the native module is linked. */
  isAvailable(): boolean {
    return native != null;
  },

  /** Whether the OS shows the call UI (false on the iOS Simulator: show your own screen there). */
  hostsSystemCallUI(): boolean {
    return native?.hostsSystemCallUI() ?? false;
  },

  /** Subscribe to call events. Call `getPendingEvents()` once after the first subscription. */
  addListener(listener: (event: CallKitEvent) => void): EventSubscription {
    return required().addListener("onCallKitEvent", listener);
  },

  addAudioRouteListener(listener: (route: AudioRoute) => void): EventSubscription {
    return required().addListener("onAudioRoute", listener);
  },

  /** Events that arrived before JS listened (cold start from a VoIP push or notification tap). */
  getPendingEvents(): Promise<CallKitEvent[]> {
    return native ? native.getPendingEvents() : Promise.resolve([]);
  },

  /** iOS PushKit token (hex). Android: always null (use FCM data messages). */
  getVoipToken(): Promise<string | null> {
    return native ? native.getVoipToken() : Promise.resolve(null);
  },

  getApnsToken(): Promise<string | null> {
    return native ? native.getApnsToken() : Promise.resolve(null);
  },

  activeCallIds(): Promise<string[]> {
    return native ? native.activeCallIds() : Promise.resolve([]);
  },

  /** iOS: report to CallKit. Android: show the full-screen CallStyle notification. */
  reportIncomingCall(call: IncomingCall): Promise<boolean> {
    return required().reportIncomingCall(
      call.callId,
      call.callerId ?? "",
      call.callerName ?? "",
      call.callerPhone ?? null,
    );
  },

  /** iOS: CXStartCallAction (call appears in the status bar and Recents). */
  startOutgoingCall(call: OutgoingCall): Promise<void> {
    return required().startOutgoingCall(call.callId, call.handle, call.displayName ?? "");
  },

  reportOutgoingConnecting(callId: string): Promise<void> {
    return required().reportOutgoingConnecting(callId);
  },

  /** The callee picked up (outgoing calls). Android: dismisses the ringing notification. */
  reportConnected(callId: string): Promise<void> {
    return required().reportConnected(callId);
  },

  /** The call ended remotely (peer hung up, failed, answered elsewhere, ...). */
  reportEnded(callId: string, reason: EndReason = "remoteEnded"): Promise<void> {
    return required().reportEnded(callId, reason);
  },

  /** Hang up from your own UI (goes through the system; emits `end`). */
  endCall(callId: string): Promise<void> {
    return required().endCall(callId);
  },

  /** Answer from your own UI (goes through the system; emits `answer`). */
  answerCall(callId: string): Promise<void> {
    return required().answerCall(callId);
  },

  setMuted(callId: string, muted: boolean): Promise<void> {
    return required().setMuted(callId, muted);
  },

  setHeld(callId: string, onHold: boolean): Promise<void> {
    return required().setHeld(callId, onHold);
  },

  audioRoute(): AudioRoute | null {
    return native?.audioRoute() ?? null;
  },

  setProximityMonitoring(enabled: boolean): void {
    native?.setProximityMonitoring(enabled);
  },

  /** Try the system UI without a push server: a fake incoming call after `delaySeconds`. */
  scheduleTestIncomingCall(delaySeconds: number, callerName = "Test call"): void {
    required().scheduleTestIncomingCall(delaySeconds, callerName);
  },

  /** Android 14+: whether the app may show full-screen intents (lock-screen ringing). */
  canUseFullScreenIntent(): Promise<boolean> {
    return native?.canUseFullScreenIntent?.() ?? Promise.resolve(true);
  },
};

export default CallKit;
