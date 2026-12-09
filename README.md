<p align="center">
  <img src="docs/brand/hero.png" alt="expo-callkit — Expo / React Native 向けの CallKit・Android 着信通知モジュール" width="100%">
</p>

<p align="center"><b>Expo / React Native 向けの CallKit・Android 着信通知モジュール。ロック中でもシステムの着信画面を表示、日本式の呼出音・話中音付き</b></p>

<p align="center">
  <a href="https://github.com/Jclaw-AI/expo-callkit/actions/workflows/ci.yml"><img alt="CI" src="https://img.shields.io/github/actions/workflow/status/Jclaw-AI/expo-callkit/ci.yml?branch=main&style=for-the-badge&label=CI&labelColor=0A0D14&color=00D2FF"></a>
  <a href="LICENSE"><img alt="License" src="https://img.shields.io/badge/License-MIT-2E5BFF?style=for-the-badge&labelColor=0A0D14"></a>
  <a href="https://jclawai.net"><img alt="JClawAI" src="https://img.shields.io/badge/JClawAI-open_source-00D2FF?style=for-the-badge&labelColor=0A0D14"></a>
</p>

<p align="center"><b>日本語</b> · <a href="README.en.md">English</a> · <a href="#インストール">インストール</a> · <a href="#制限事項">制限事項</a> · <a href="https://jclawai.net">jclawai.net</a></p>

## なぜ作ったか

React Native / Expo で VoIP 通話アプリを作ると、最後に必ずぶつかるのが「アプリを閉じているときの着信」です。

- **そのまま使える CallKit / Android 着信モジュールがない。** 代表的なライブラリは更新が止まっていたり、Expo の config plugin がなかったりして、Expo SDK の最新版にそのまま入れられません。
- **バックグラウンドやロック中でも、システムの着信画面を出せる。** iOS は PushKit の VoIP プッシュを受けたら JS の起動を待たずにネイティブで CallKit に報告します（iOS のルール上、これをしないとアプリが落とされます）。Android は CallStyle のフルスクリーン通知で、ロック画面に「応答 / 拒否」を出します。
- **日本式の呼出音・話中音を同梱。** 「プルルル」の呼出音（400 Hz・16 Hz 変調・1 秒鳴って 2 秒休み）と「ツーツー」の話中音を、録音ではなく数式で生成した WAV で入れています。生成スクリプトも同梱しているので、周期や音量を自由に変えられます。
- **実際にリリースしている通話アプリで使っているコードがベースです。** そこから製品固有の部分を外し、単体のライブラリにしました。

## 特長

- iOS：CallKit（着信・発信・応答・終了・ミュート・保留）、PushKit の VoIP トークン取得、`call_ended` サイレントプッシュでの着信画面の自動終了
- Android：CallStyle の着信通知（フルスクリーンインテント、応答 / 拒否ボタン、45 秒でタイムアウト）
- アプリ未起動時のイベントはネイティブ側でキューし、JS が起動したら `getPendingEvents()` で受け取れる
- 音声出力先（受話口 / スピーカー / Bluetooth / ヘッドセット）の取得と変更通知、近接センサーによる画面オフ
- LiveKit や react-native-webrtc を使っている場合、CallKit の音声セッション開始・終了を WebRTC に自動で伝える（依存関係は増えません）
- Expo config plugin で Info.plist（Background Modes、マイク権限）と entitlements を自動設定
- 着信画面をプッシュサーバーなしで試せる `scheduleTestIncomingCall()`

## 技術的なポイント

- **VoIP プッシュは JS を待たない。** PushKit の登録は `ExpoAppDelegateSubscriber` でアプリ起動直後に行い、プッシュを受けたら同じ処理の中で CallKit に報告してから completion を呼びます。React Native がまだ起動していなくても間に合います。想定外のペイロードでも、iOS の要件どおりダミーの着信を報告してすぐ終了させます。
- **イベントを落とさない。** CallKit の操作（応答・終了など）はネイティブのシングルトンが受け、JS のリスナーがいないあいだは最大 64 件までキューします。コールドスタートで「応答」を押した場合も、JS 側で通話をつなげられます。
- **自分の UI から操作してもシステムと食い違わない。** アプリ内の応答・終了・ミュートは直接状態を変えず、`CXAnswerCallAction` などのトランザクションとして CallKit に依頼します。ロック画面、Dynamic Island、履歴の表示がアプリと常に一致します。
- **複数端末への着信に対応。** サーバーが `call_ended`（`state: "active"`）を全端末に送っても、応答した端末だけは通話を維持し、ほかの端末は「別の端末で応答」として着信画面を閉じます。
- **WebRTC への依存はゼロ。** 音声セッションの通知は `LKRTCAudioSession` / `RTCAudioSession` を実行時に探して呼ぶので、WebRTC を使わないアプリでもそのままビルドできます。

## インストール

Expo SDK 57（React Native 0.86）で動作確認しています。Expo Go では動きません。[Development build](https://docs.expo.dev/develop/development-builds/introduction/) を使ってください。

```bash
npx expo install @jclaw-ai/expo-callkit
```

`app.json` に config plugin を追加します。

```json
{
  "expo": {
    "plugins": [
      ["@jclaw-ai/expo-callkit", { "apsEnvironment": "production" }]
    ]
  }
}
```

| オプション | 既定値 | 説明 |
|---|---|---|
| `voipPush` | `true` | 起動時に PushKit を登録し、Background Modes に `voip` `audio` `remote-notification` を追加 |
| `apsEnvironment` | なし | `aps-environment` entitlement（`development` / `production`）。VoIP プッシュに必要 |
| `includesCallsInRecents` | `true` | iPhone の「履歴」に通話を表示するか |
| `iconTemplate` | なし | CallKit 画面のアプリボタンに出すモノクロ PNG（透過、約 40×40 pt） |
| `ringtone` | システムの着信音 | CallKit の着信音（.caf / .wav / .aiff、30 秒以内） |
| `microphonePermission` | 日英の定型文 | `NSMicrophoneUsageDescription`。未設定のときだけ追加。`false` で追加しない |

その後 `npx expo prebuild` または `npx expo run:ios` / `run:android` でネイティブプロジェクトを生成してください。

## 使い方

```ts
import CallKit, { CallTones } from "@jclaw-ai/expo-callkit";

// 1. イベントを購読（アプリ起動時に 1 回）
const sub = CallKit.addListener((event) => {
  switch (event.type) {
    case "voipToken": /* サーバーに登録 */ break;
    case "answer":    /* 音声・映像の接続を開始 */ break;
    case "end":       /* 相手に終了を通知 */ break;
  }
});
// コールドスタート前に起きたイベント
for (const event of await CallKit.getPendingEvents()) { /* 同じ処理 */ }

// 2. 着信（フォアグラウンドで受けたとき。バックグラウンドは VoIP プッシュでネイティブが表示）
await CallKit.reportIncomingCall({ callId: "c1", callerName: "山田 太郎" });

// 3. 発信
await CallKit.startOutgoingCall({ callId: "c2", handle: "+15555550100", displayName: "サポート窓口" });
await CallKit.reportConnected("c2"); // 相手が応答したら

// 4. アプリ内の操作
await CallKit.setMuted("c2", true);
await CallKit.endCall("c2");            // 自分が切る
await CallKit.reportEnded("c1", "remoteEnded"); // 相手が切った
```

### 呼出音・話中音

`CallTones` は Metro の asset なので、`expo-audio` などでそのまま再生できます。各ファイルは 1 周期分なので、ループ再生してください。

```ts
import { createAudioPlayer } from "expo-audio";

const player = createAudioPlayer(CallTones.ringbackJP);
player.loop = true;
player.play();
```

| 名前 | 音 |
|---|---|
| `ringbackJP` | 日本の呼出音：400 Hz を 16 Hz で変調、1 秒オン / 2 秒オフ |
| `busyJP` | 日本の話中音：400 Hz、0.5 秒オン / 0.5 秒オフ |
| `ringbackUS` / `busyUS` | 北米の呼出音（440 + 480 Hz、2 / 4 秒）と話中音（480 + 620 Hz、0.5 / 0.5 秒） |
| `callEnd` | 通話終了の短い 2 音 |
| `reconnect` | 再接続中に 4 秒ごとに鳴らす短い音 |

音は `python3 scripts/gen-call-tones.py` で再生成できます（標準ライブラリのみ、16 kHz モノラル）。

### VoIP プッシュのペイロード（iOS）

サーバーから APNs の VoIP プッシュ（`apns-push-type: voip`、トピックは `<bundle id>.voip`）を、次の形で送ってください。`data` の下に入れても読み取ります。

```json
{
  "type": "incoming_call",
  "call_id": "c1",
  "caller_id": "user-42",
  "caller_name": "山田 太郎",
  "caller_phone": "+15555550100"
}
```

`caller_phone` が E.164 形式（例 `+81...`）なら、iPhone の連絡先の名前で表示されます。サンプルの `+1 555-01xx` は架空の番号です。着信を止めるときは、通常の APNs でサイレントプッシュ（`content-available: 1`）を `{ "type": "call_ended", "call_id": "c1", "state": "missed" }` の形で送ります。`state` は `active`（別の端末で応答）、`rejected`、`missed`、その他（相手が終了）です。

Android ではこのライブラリはプッシュを受け取りません。FCM のデータメッセージをお使いのライブラリ（`@react-native-firebase/messaging` など）で受け、`CallKit.reportIncomingCall()` を呼んでください。

## サンプルアプリ

[`example/`](example) に、着信・発信・応答・ミュート・終了と呼出音・話中音を試せる最小のアプリがあります。

```bash
npm install && npm run build
cd example && npm install
npx expo run:ios      # 実機推奨。シミュレーターでは CallKit の画面は出ません
npx expo run:android
```

「5 秒後に着信」を押してすぐ端末をロックすると、プッシュサーバーなしでロック画面の着信を確認できます。

## 制限事項

- **対応バージョン**：iOS 16.4 以上、Android 7.0（API 24）以上。Expo SDK 57 / React Native 0.86 で確認。New Architecture 対応（Expo Modules API）。
- **VoIP プッシュと証明書はご自身で用意してください。** Apple Developer での Push Notifications の有効化、VoIP 用の証明書または APNs 認証キー（.p8）、プッシュを送るサーバーはこのライブラリに含まれません。
- **iOS シミュレーターでは CallKit の画面は出ません。** `hostsSystemCallUI()` が `false` を返すので、そのときはアプリ内の画面を出してください。
- **Android は ConnectionService（Telecom）未対応です。** 着信は CallStyle 通知で表示します。そのため、Android の電話アプリの履歴には残らず、Bluetooth 機器の応答ボタンや他の通話との切り替えは OS に統合されません。発信・ミュート・保留は JS にイベントを返すだけです。
- **Android 14 以降のフルスクリーン通知**：Google Play のポリシー上、`USE_FULL_SCREEN_INTENT` が自動で許可されるのは通話・アラームが主な機能のアプリだけです。`canUseFullScreenIntent()` で確認し、許可がなければ設定画面へ案内してください（許可がなくても通常のヘッドアップ通知は出ます）。
- **iOS 13 以降のルール**：VoIP プッシュを受けたら必ず CallKit に着信を報告する必要があります。通話以外の用途に VoIP プッシュを使うとアプリが落とされ、プッシュが届かなくなります。
- **音声・映像の通話そのもの（WebRTC など）は含みません。** このライブラリが受け持つのは OS の通話 UI と着信の部分です。
- ビデオ通話、グループ通話の表示、LiveCommunicationKit には今のところ対応していません。

## コントリビュート

Issue や Pull Request を歓迎します。[CONTRIBUTING.md](CONTRIBUTING.md) をご覧ください。
質問や雑談は [JClawAI コミュニティ](https://jclawai.net) へどうぞ。

## ライセンス

[MIT](LICENSE)

---

<a href="https://jclawai.net">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/brand/logotype-dark-bg.svg">
    <img alt="JClawAI" src="docs/brand/logotype.svg" width="140">
  </picture>
</a>

JClawAI は、日本の AI 開発者とアプリ開発者のためのオープンソースコミュニティです。現場で使っているツールを、そのまま公開しています。 → [jclawai.net](https://jclawai.net)

Powered by APIRouter — [apirouter.jp](https://apirouter.jp/register?aff=jclawai-expo-callkit&utm_source=github&utm_medium=readme&utm_campaign=expo-callkit)（JClawAI を運営するチームのサービスです。このライブラリ自体は AI API を使いません）
