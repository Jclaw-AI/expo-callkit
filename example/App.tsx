import { createAudioPlayer, setAudioModeAsync, type AudioPlayer } from "expo-audio";
import { StatusBar } from "expo-status-bar";
import { useCallback, useEffect, useRef, useState } from "react";
import { Pressable, SafeAreaView, ScrollView, StyleSheet, Text, View } from "react-native";

import CallKit, { CallTones, type CallKitEvent, type CallToneName } from "@jclaw-ai/expo-callkit";

type Call = { id: string; direction: "in" | "out"; state: "ringing" | "active"; muted: boolean };

const newId = () => `demo-${Date.now().toString(36)}`;

export default function App() {
  const [call, setCall] = useState<Call | null>(null);
  const [log, setLog] = useState<string[]>([]);
  const [voipToken, setVoipToken] = useState<string | null>(null);
  const player = useRef<AudioPlayer | null>(null);
  const connectTimer = useRef<ReturnType<typeof setTimeout> | null>(null);

  const write = useCallback((line: string) => {
    const time = new Date().toLocaleTimeString();
    setLog((prev) => [`${time}  ${line}`, ...prev].slice(0, 40));
  }, []);

  const stopTone = useCallback(() => {
    player.current?.remove();
    player.current = null;
  }, []);

  const playTone = useCallback(
    async (name: CallToneName, loop = true) => {
      stopTone();
      await setAudioModeAsync({ playsInSilentMode: true, allowsRecording: false });
      const p = createAudioPlayer(CallTones[name]);
      p.loop = loop;
      p.play();
      player.current = p;
    },
    [stopTone],
  );

  // Events from the system call UI (CallKit / Android notification).
  useEffect(() => {
    if (!CallKit.isAvailable()) {
      write("ネイティブモジュールがありません（Expo Go では動きません）");
      return;
    }
    const handle = (event: CallKitEvent) => {
      write(JSON.stringify(event));
      switch (event.type) {
        case "voipToken":
          setVoipToken(event.token);
          break;
        case "incoming":
          setCall({ id: event.callId, direction: "in", state: "ringing", muted: false });
          break;
        case "answer":
          // Connect your media (WebRTC, LiveKit, ...) here.
          setCall((c) => (c && c.id === event.callId ? { ...c, state: "active" } : c));
          break;
        case "mute":
          setCall((c) => (c && c.id === event.callId ? { ...c, muted: event.muted } : c));
          break;
        case "end":
        case "ended":
          stopTone();
          if (connectTimer.current) clearTimeout(connectTimer.current);
          setCall((c) => (c && c.id === event.callId ? null : c));
          break;
      }
    };
    const sub = CallKit.addListener(handle);
    CallKit.getPendingEvents().then((events) => events.forEach(handle));
    CallKit.getVoipToken().then(setVoipToken);
    return () => sub.remove();
  }, [stopTone, write]);

  const incomingNow = () =>
    CallKit.reportIncomingCall({ callId: newId(), callerName: "山田 太郎" }).catch((e) => write(String(e)));

  const incomingLater = () => {
    CallKit.scheduleTestIncomingCall(5, "山田 太郎");
    write("5 秒後に着信します。いまロックしてみてください");
  };

  const outgoing = async () => {
    const id = newId();
    try {
      await CallKit.startOutgoingCall({ callId: id, handle: "+15555550100", displayName: "サポート窓口" });
    } catch (e) {
      write(String(e));
      return;
    }
    setCall({ id, direction: "out", state: "ringing", muted: false });
    await CallKit.reportOutgoingConnecting(id);
    await playTone("ringbackJP");
    // Pretend the callee answers after 6 seconds.
    connectTimer.current = setTimeout(async () => {
      stopTone();
      await CallKit.reportConnected(id);
      setCall((c) => (c && c.id === id ? { ...c, state: "active" } : c));
      write("相手が応答しました（デモ）");
    }, 6000);
  };

  const answer = () => call && CallKit.answerCall(call.id).catch((e) => write(String(e)));
  const toggleMute = () => call && CallKit.setMuted(call.id, !call.muted);
  const hangUp = () => call && CallKit.endCall(call.id);
  const remoteHangUp = () => {
    if (!call) return;
    CallKit.reportEnded(call.id, "remoteEnded");
    playTone("callEnd", false);
  };

  return (
    <SafeAreaView style={styles.root}>
      <StatusBar style="auto" />
      <ScrollView contentContainerStyle={styles.content}>
        <Text style={styles.title}>expo-callkit</Text>
        <Text style={styles.note}>
          システム UI: {CallKit.hostsSystemCallUI() ? "あり" : "なし（シミュレーター）"}
          {"\n"}VoIP token: {voipToken ? `${voipToken.slice(0, 12)}…` : "—"}
        </Text>

        <Text style={styles.section}>通話: {call ? `${call.direction === "in" ? "着信" : "発信"} / ${call.state}${call.muted ? " / ミュート" : ""}` : "なし"}</Text>

        <View style={styles.grid}>
          <Button label="着信を表示" onPress={incomingNow} />
          <Button label="5 秒後に着信" onPress={incomingLater} />
          <Button label="発信" onPress={outgoing} />
          <Button label="応答" onPress={answer} disabled={!call || call.state !== "ringing" || call.direction !== "in"} />
          <Button label={call?.muted ? "ミュート解除" : "ミュート"} onPress={toggleMute} disabled={!call} />
          <Button label="終了" onPress={hangUp} disabled={!call} />
          <Button label="相手が切った" onPress={remoteHangUp} disabled={!call} />
          <Button label="話中音" onPress={() => playTone("busyJP")} />
          <Button label="音を止める" onPress={stopTone} />
        </View>

        <Text style={styles.section}>イベント</Text>
        {log.map((line, i) => (
          <Text key={i} style={styles.log}>
            {line}
          </Text>
        ))}
      </ScrollView>
    </SafeAreaView>
  );
}

function Button({ label, onPress, disabled }: { label: string; onPress: () => unknown; disabled?: boolean }) {
  return (
    <Pressable
      onPress={onPress}
      disabled={disabled}
      style={({ pressed }) => [styles.button, disabled && styles.disabled, pressed && styles.pressed]}
    >
      <Text style={styles.buttonText}>{label}</Text>
    </Pressable>
  );
}

const styles = StyleSheet.create({
  root: { flex: 1 },
  content: { padding: 16, gap: 8 },
  title: { fontSize: 24, fontWeight: "700" },
  note: { color: "#666" },
  section: { marginTop: 12, fontSize: 16, fontWeight: "600" },
  grid: { flexDirection: "row", flexWrap: "wrap", gap: 8 },
  button: { backgroundColor: "#1f6feb", paddingVertical: 10, paddingHorizontal: 14, borderRadius: 8 },
  disabled: { opacity: 0.35 },
  pressed: { opacity: 0.7 },
  buttonText: { color: "white", fontWeight: "600" },
  log: { fontFamily: "Menlo", fontSize: 11, color: "#444" },
});
