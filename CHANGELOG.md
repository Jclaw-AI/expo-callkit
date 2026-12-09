# Changelog

このプロジェクトの主な変更を記録します。形式は [Keep a Changelog](https://keepachangelog.com/ja/1.1.0/)、バージョンは [Semantic Versioning](https://semver.org/lang/ja/) に従います。

All notable changes to this project are documented here. The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/) and versions follow [Semantic Versioning](https://semver.org/).

## [Unreleased]

### 修正 / Fixed
- サンプルアプリが Android でビルドできなかった問題（SDK 58 の `expo-asset` が入っていた）と、CI の iOS ビルドが古い Xcode で失敗していた問題を修正。ライブラリ本体の変更はありません / Fixed the example app's Android build (SDK 58 `expo-asset` was installed) and the CI iOS build failing on an old Xcode; no library changes

## [0.1.0] - 2026-12-09

### 追加 / Added
- 最初の公開リリース / Initial public release
- iOS：CallKit による着信・発信・応答・終了・ミュート・保留、PushKit の VoIP プッシュでのネイティブ着信表示、`call_ended` プッシュでの自動終了 / iOS: CallKit incoming, outgoing, answer, end, mute and hold; native incoming UI from PushKit VoIP pushes; `call_ended` pushes dismiss the UI
- Android：CallStyle のフルスクリーン着信通知（応答 / 拒否） / Android: CallStyle full-screen incoming-call notification (answer / decline)
- 日本と北米の呼出音・話中音、生成スクリプト `scripts/gen-call-tones.py` / Japanese and North American ringback and busy tones with the generator script
- Expo config plugin（Background Modes、`aps-environment`、着信音、CallKit アイコン） / Expo config plugin (background modes, `aps-environment`, ringtone, CallKit icon)
- 着信・発信・応答・ミュート・終了を試せるサンプルアプリ / Example app for incoming, outgoing, answer, mute and end

[Unreleased]: https://github.com/Jclaw-AI/expo-callkit/compare/v0.1.0...HEAD
[0.1.0]: https://github.com/Jclaw-AI/expo-callkit/releases/tag/v0.1.0
