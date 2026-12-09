import { NativeModule, requireOptionalNativeModule } from "expo";

import type { AudioRoute, CallKitEvent, EndReason, ExpoCallKitEvents } from "./ExpoCallKit.types";

export declare class ExpoCallKitNativeModule extends NativeModule<ExpoCallKitEvents> {
  isSupported(): boolean;
  /** iOS: false on the Simulator (CallKit has no in-call UI there). Android: true. */
  hostsSystemCallUI(): boolean;
  audioRoute(): AudioRoute;
  /** Screen off near the ear (iOS proximity monitoring / Android wake lock). */
  setProximityMonitoring(enabled: boolean): void;
  /** Synthetic incoming call after `delay` seconds, timed natively (iOS: fires with the phone locked). */
  scheduleTestIncomingCall(delay: number, callerName: string): void;
  getVoipToken(): Promise<string | null>;
  getApnsToken(): Promise<string | null>;
  getPendingEvents(): Promise<CallKitEvent[]>;
  activeCallIds(): Promise<string[]>;
  reportIncomingCall(
    callId: string,
    callerId: string,
    callerName: string,
    callerPhone: string | null,
  ): Promise<boolean>;
  startOutgoingCall(callId: string, handle: string, displayName: string): Promise<void>;
  reportOutgoingConnecting(callId: string): Promise<void>;
  reportConnected(callId: string): Promise<void>;
  reportEnded(callId: string, reason: EndReason): Promise<void>;
  endCall(callId: string): Promise<void>;
  answerCall(callId: string): Promise<void>;
  setMuted(callId: string, muted: boolean): Promise<void>;
  setHeld(callId: string, onHold: boolean): Promise<void>;
  /** Android 14+: whether full-screen intents are allowed. */
  canUseFullScreenIntent?(): Promise<boolean>;
}

/** null where the native module is not linked (web, Expo Go). */
export default requireOptionalNativeModule<ExpoCallKitNativeModule>("ExpoCallKit");
