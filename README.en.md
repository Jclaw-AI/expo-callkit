<p align="center">
  <img src="docs/brand/hero.png" alt="expo-callkit — CallKit and Android incoming-call module for Expo / React Native" width="100%">
</p>

<p align="center"><b>CallKit and Android incoming-call module for Expo / React Native: system call UI even when locked, with Japanese-style ringback and busy tones</b></p>

<p align="center">
  <a href="https://github.com/Jclaw-AI/expo-callkit/actions/workflows/ci.yml"><img alt="CI" src="https://img.shields.io/github/actions/workflow/status/Jclaw-AI/expo-callkit/ci.yml?branch=main&style=for-the-badge&label=CI&labelColor=0A0D14&color=00D2FF"></a>
  <a href="LICENSE"><img alt="License" src="https://img.shields.io/badge/License-MIT-2E5BFF?style=for-the-badge&labelColor=0A0D14"></a>
  <a href="https://jclawai.net"><img alt="JClawAI" src="https://img.shields.io/badge/JClawAI-open_source-00D2FF?style=for-the-badge&labelColor=0A0D14"></a>
</p>

<p align="center"><a href="README.md">日本語</a> · <b>English</b> · <a href="#install">Install</a> · <a href="#limitations">Limitations</a> · <a href="https://jclawai.net">jclawai.net</a></p>

## Why

Every VoIP app built with React Native / Expo eventually hits the same wall: incoming calls while the app is closed.

- **There is no ready-to-use CallKit / Android incoming-call module for current Expo.** The well-known libraries are unmaintained or lack an Expo config plugin.
- **System call UI in the background and on the lock screen.** On iOS, a PushKit VoIP push is reported to CallKit natively, without waiting for JS (iOS terminates apps that don't). On Android, a CallStyle full-screen notification shows Answer / Decline on the lock screen.
- **Japanese-style ringback and busy tones included**, generated from math (not recordings), with the generator script, so you can change cadence and volume.
- **Based on code from a calling app we have actually shipped**, with the product-specific parts removed.

## Features

- iOS: CallKit (incoming, outgoing, answer, end, mute, hold), PushKit VoIP token, `call_ended` silent pushes that dismiss the ringing UI
- Android: CallStyle incoming-call notification (full-screen intent, Answer / Decline, 45 s timeout)
- Events that happen before JS starts are queued natively and delivered by `getPendingEvents()`
- Audio route (receiver / speaker / Bluetooth / headset) with change events; proximity screen-off
- With LiveKit or react-native-webrtc, CallKit audio-session activation is forwarded to WebRTC automatically (no extra dependency)
- Expo config plugin for Info.plist (background modes, microphone) and entitlements
- `scheduleTestIncomingCall()` to try the lock-screen UI without a push server

## Under the hood

- **VoIP pushes never wait for JS.** PushKit is registered from an `ExpoAppDelegateSubscriber` at launch, and each push is reported to CallKit before its completion handler runs, even if React Native has not started. Unexpected payloads are reported as a placeholder call and ended at once, as iOS requires.
- **No lost events.** A native singleton receives CallKit actions and queues up to 64 events while no JS listener exists, so an "Answer" tapped during a cold start still connects the call.
- **Your UI never disagrees with the system.** In-app answer / end / mute are sent to CallKit as transactions (`CXAnswerCallAction`, ...) instead of changing state directly, so the lock screen, Dynamic Island and Recents always match the app.
- **Multi-device ringing.** When the server sends `call_ended` with `state: "active"` to every device, the device that answered keeps its call and the others close the UI as "answered elsewhere".
- **Zero WebRTC dependency.** `LKRTCAudioSession` / `RTCAudioSession` are looked up at runtime, so apps without WebRTC build unchanged.

## Install

Tested with Expo SDK 57 (React Native 0.86). Expo Go is not supported; use a [development build](https://docs.expo.dev/develop/development-builds/introduction/).

```bash
npx expo install @jclaw-ai/expo-callkit
```

Add the config plugin to `app.json`:

```json
{
  "expo": {
    "plugins": [
      ["@jclaw-ai/expo-callkit", { "apsEnvironment": "production" }]
    ]
  }
}
```

| Option | Default | Description |
|---|---|---|
| `voipPush` | `true` | Register PushKit at launch; add the `voip`, `audio`, `remote-notification` background modes |
| `apsEnvironment` | none | `aps-environment` entitlement (`development` / `production`), needed for VoIP pushes |
| `includesCallsInRecents` | `true` | Show calls in the iPhone Recents list |
| `iconTemplate` | none | Monochrome transparent PNG (about 40×40 pt) for the app button on the CallKit screen |
| `ringtone` | system ringtone | CallKit ringtone (.caf / .wav / .aiff, 30 s or shorter) |
| `microphonePermission` | Japanese + English text | `NSMicrophoneUsageDescription`, added only when missing; `false` skips it |

Then run `npx expo prebuild`, or `npx expo run:ios` / `run:android`.

## Usage

```ts
import CallKit, { CallTones } from "@jclaw-ai/expo-callkit";

// 1. Subscribe once at app start
const sub = CallKit.addListener((event) => {
  switch (event.type) {
    case "voipToken": /* register with your server */ break;
    case "answer":    /* start media */ break;
    case "end":       /* tell the other side */ break;
  }
});
// Events from before JS started
for (const event of await CallKit.getPendingEvents()) { /* same handling */ }

// 2. Incoming call received in the foreground (in the background, the VoIP push shows it natively)
await CallKit.reportIncomingCall({ callId: "c1", callerName: "Taro Yamada" });

// 3. Outgoing call
await CallKit.startOutgoingCall({ callId: "c2", handle: "+15555550100", displayName: "Support" });
await CallKit.reportConnected("c2"); // when the callee answers

// 4. In-app controls
await CallKit.setMuted("c2", true);
await CallKit.endCall("c2");                     // you hang up
await CallKit.reportEnded("c1", "remoteEnded");  // they hung up
```

### Ringback and busy tones

`CallTones` are Metro assets; play them with `expo-audio` or any player. Each file is one cadence period, so loop it.

```ts
import { createAudioPlayer } from "expo-audio";

const player = createAudioPlayer(CallTones.ringbackJP);
player.loop = true;
player.play();
```

| Name | Sound |
|---|---|
| `ringbackJP` | Japanese ringback: 400 Hz modulated at 16 Hz, 1 s on / 2 s off |
| `busyJP` | Japanese busy: 400 Hz, 0.5 s on / 0.5 s off |
| `ringbackUS` / `busyUS` | North American ringback (440 + 480 Hz, 2 / 4 s) and busy (480 + 620 Hz, 0.5 / 0.5 s) |
| `callEnd` | Two short beeps at the end of a call |
| `reconnect` | Short beep every 4 s while reconnecting |

Regenerate with `python3 scripts/gen-call-tones.py` (standard library only, 16 kHz mono).

### VoIP push payload (iOS)

Send an APNs VoIP push (`apns-push-type: voip`, topic `<bundle id>.voip`) like this (also read from under `data`):

```json
{
  "type": "incoming_call",
  "call_id": "c1",
  "caller_id": "user-42",
  "caller_name": "Taro Yamada",
  "caller_phone": "+15555550100"
}
```

With an E.164 `caller_phone` (e.g. `+81...`), iOS shows the name from the user's contacts. The `+1 555-01xx` numbers in the samples are fictional. To stop ringing, send a regular silent push (`content-available: 1`) with `{ "type": "call_ended", "call_id": "c1", "state": "missed" }`. `state` is `active` (answered on another device), `rejected`, `missed`, or anything else (ended by the caller).

On Android this library does not receive pushes. Receive an FCM data message with your push library (e.g. `@react-native-firebase/messaging`) and call `CallKit.reportIncomingCall()`.

## Example app

[`example/`](example) is a minimal app for incoming / outgoing calls, answer, mute, end, and the tones.

```bash
npm install && npm run build
cd example && npm install
npx expo run:ios      # a real device is recommended; the Simulator has no CallKit UI
npx expo run:android
```

Tap "5 秒後に着信" (incoming call in 5 s) and lock the phone to see the lock-screen UI without a push server.

## Limitations

- **Supported versions:** iOS 16.4+, Android 7.0 (API 24)+. Tested with Expo SDK 57 / React Native 0.86. New Architecture ready (Expo Modules API).
- **VoIP push and certificates are up to you.** Enabling Push Notifications in Apple Developer, a VoIP certificate or APNs auth key (.p8), and the push server are not part of this library.
- **No CallKit UI on the iOS Simulator.** `hostsSystemCallUI()` returns `false` there; show your own screen.
- **No Android ConnectionService (Telecom) yet.** Incoming calls use a CallStyle notification, so calls do not appear in the Android dialer's history, and Bluetooth answer buttons or switching between calls are not integrated with the OS. Outgoing / mute / hold only emit JS events on Android.
- **Full-screen notifications on Android 14+:** under Google Play policy, `USE_FULL_SCREEN_INTENT` is granted automatically only to apps whose core function is calling or alarms. Check `canUseFullScreenIntent()` and send users to settings if needed (a regular heads-up notification is still shown).
- **iOS 13+ rule:** every VoIP push must report a call to CallKit. Using VoIP pushes for anything else gets the app terminated and its pushes cut off.
- **Media is not included.** This library handles the OS call UI and incoming calls, not audio / video transport (WebRTC etc.).
- Video calls, group-call display and LiveCommunicationKit are not supported yet.

## Contributing

Issues and pull requests are welcome. See [CONTRIBUTING.md](CONTRIBUTING.md).
Questions and chat: [JClawAI community](https://jclawai.net).

## License

[MIT](LICENSE)

---

<a href="https://jclawai.net">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/brand/logotype-dark-bg.svg">
    <img alt="JClawAI" src="docs/brand/logotype.svg" width="140">
  </picture>
</a>

JClawAI is an open-source community for AI developers and app builders in Japan. We publish the tools we use in production as they are. → [jclawai.net](https://jclawai.net)

Powered by APIRouter — [apirouter.jp](https://apirouter.jp/register?aff=jclawai-expo-callkit&utm_source=github&utm_medium=readme&utm_campaign=expo-callkit) (run by the team behind JClawAI; this library itself does not use any AI API).
