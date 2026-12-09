/** Events from the system call UI, queued natively until JS listens. */
export type CallKitEvent =
  /** iOS: PushKit VoIP token (hex), null when invalidated. Send it to your push server. */
  | { type: "voipToken"; token: string | null }
  /** iOS: regular APNs token (hex), for background `call_ended` pushes. */
  | { type: "apnsToken"; token: string }
  /** The system is showing an incoming call. */
  | {
      type: "incoming";
      callId: string;
      callerId?: string;
      callerName?: string;
      callerPhone?: string;
      fromPush?: boolean;
    }
  /** The system refused the incoming call (Do Not Disturb, blocked, ...). */
  | { type: "incomingFailed"; callId: string; error?: number }
  /** An outgoing call was started on the system side. */
  | { type: "start"; callId: string }
  /** The user answered (system UI, notification or `answerCall`). Connect your media now. */
  | { type: "answer"; callId: string }
  /** Android: the user tapped the incoming-call notification (open your call screen). */
  | { type: "show"; callId: string }
  /** The user ended or declined the call locally. */
  | { type: "end"; callId: string; outgoing?: boolean; answered?: boolean }
  /** The call was ended with `reportEnded` or by a `call_ended` push. */
  | { type: "ended"; callId: string; reason?: EndReason }
  | { type: "mute"; callId: string; muted: boolean }
  | { type: "hold"; callId: string; onHold: boolean }
  /** iOS: CallKit activated the audio session. Start audio I/O now. */
  | { type: "audioActivated" }
  | { type: "audioDeactivated" }
  | { type: "audioError"; code?: number }
  /** iOS: CallKit reset; every call is gone. */
  | { type: "reset"; callIds?: string[] }
  /** iOS: a `call_ended` push with state "active" for the call this device answered: ignored. */
  | { type: "endedPushIgnored"; callId: string }
  /** iOS: call request from Contacts, Siri or `tel:` links (default calling app). */
  | { type: "dialRequest"; handle: string };

export type EndReason =
  | "remoteEnded"
  | "failed"
  | "unanswered"
  | "answeredElsewhere"
  | "declinedElsewhere";

/** Current audio output. */
export type AudioRoute = {
  kind: "receiver" | "speaker" | "bluetooth" | "headset" | "car" | "airplay" | "other";
  name: string;
};

export type ExpoCallKitEvents = {
  onCallKitEvent(event: CallKitEvent): void;
  onAudioRoute(route: AudioRoute): void;
};
