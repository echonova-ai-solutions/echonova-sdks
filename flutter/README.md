# EchoNova agent calls for Flutter

Voice calls with [EchoNova](https://echonova.ai) agents in Flutter apps on Android and iOS, built on the [`echonova_ai`](https://pub.dev/packages/echonova_ai) package.

> **Status: early release.** Before `1.0.0`, a new version may still change the interface. See the [changelog](CHANGELOG.md).

- `client.agents.sessions.connect(agentId)` starts a voice session and joins its call; `AgentCall.join` joins a session your server started.
- The microphone turns on when the agent's greeting has finished, so the greeting is never heard as the user.
- Typed events: transcripts, agent state, tool calls, silence warnings, interruptions and why the call ended.
- Client tools: the agent calls your Dart handlers and gets their result.
- Every call ends with exactly one `CallEnded` event.

## Install

```sh
flutter pub add echonova_ai_flutter
```

The core package, [`echonova_ai`](https://pub.dev/packages/echonova_ai), comes with it: import only `echonova_ai_flutter`, which also exports everything in `echonova_ai`.

Requires Flutter 3.38 or later (Dart 3.10), iOS 13 or later and Android 5.0 (API 21) or later.

### iOS

In `ios/Runner/Info.plist`, say why the app uses the microphone, and keep the call going when the app is in the background:

```xml
<key>NSMicrophoneUsageDescription</key>
<string>The interview uses your microphone so you can talk to the agent.</string>
<key>UIBackgroundModes</key>
<array>
  <string>audio</string>
</array>
```

### Android

In `android/app/src/main/AndroidManifest.xml`:

```xml
<uses-permission android:name="android.permission.INTERNET" />
<uses-permission android:name="android.permission.RECORD_AUDIO" />
<uses-permission android:name="android.permission.ACCESS_NETWORK_STATE" />
<uses-permission android:name="android.permission.CHANGE_NETWORK_STATE" />
<uses-permission android:name="android.permission.MODIFY_AUDIO_SETTINGS" />
<uses-permission android:name="android.permission.BLUETOOTH" android:maxSdkVersion="30" />
<uses-permission android:name="android.permission.BLUETOOTH_CONNECT" />
```

## Quick start

Moving from your own LiveKit code? See [Moving from your own LiveKit code](../docs/guides/flutter-from-livekit.md).

In an app, the API key stays on your server. Create the client with `EchoNova.proxy`, pointing at your backend. Your backend forwards the agent session routes with the key; the repository's [proxy examples](https://github.com/echonova-ai-solutions/echonova-sdks/tree/main/proxy-examples) do this.

```dart
import 'package:echonova_ai_flutter/echonova_ai_flutter.dart';

final client = EchoNova.proxy(
  baseUrl: Uri.parse('https://your-backend.example/echonova'),
  auth: () async => {'Authorization': 'Bearer ${await signedInUserToken()}'},
);

final call = await client.agents.sessions.connect(
  'agt_...',
  config: AgentSessionConfig(
    clientTools: [
      ClientTool('save_answer', (params) async {
        await answers.save(params['question_id'], params['text']);
        return {'saved': true};
      }),
      const ClientTool.event('show_question'),
    ],
  ),
);

call.events.listen((event) {
  switch (event) {
    case UserTranscript(:final text, :final isFinal):
      ui.showUser(text, isFinal);
    case AgentTranscript(:final text):
      ui.showAgent(text);
    case ToolCalled(name: 'show_question', :final parameters):
      ui.showQuestion(parameters);
    case CallEnded(:final reason):
      ui.ended(reason);
    default:
      break;
  }
});

// When the user is done:
await call.hangUp();
```

`connect` opens the microphone first, so the permission prompt comes before the session starts. It throws `ArgumentError` for invalid client tools before anything starts, an `EchoNovaException` when the session can't be started, and the platform's error when the microphone can't be opened or the call can't be joined. If joining fails, the session it started is ended.

The full example is in [example/main.dart](example/main.dart).

### Sessions your server starts

If your server starts the session (with `client.agents.sessions.start` and the API key), send the room address and token to the app, and join there:

```dart
final call = await AgentCall.join(wsUrl: wsUrl, token: token);
```

The token is secret: send it only to the app that joins. `hangUp` then only leaves the call; the agent ends the session when it sees the user leave.

## Events

`call.events` is a broadcast stream. Events from before your first listener are kept and delivered to it.

| Event | When |
| --- | --- |
| `UserTranscript` | The user's speech, as the agent transcribed it. Partial updates repeat the whole text with the same `segmentId` until `isFinal`. The agent publishes the user's transcripts in the user's name, naming the user's microphone track; only those and the agent's own are used. A transcript from any other participant, or in the user's name without the user's own track, is ignored. |
| `AgentTranscript` | What the agent says, the same way. |
| `AgentStateChanged` | The agent is `initializing`, `idle`, `listening`, `thinking` or `speaking`. |
| `AgentReady` | The agent joined and its session started, before the greeting. |
| `OpeningDone` | The greeting finished playing. |
| `SilenceWarning` | The agent spoke its idle check-in; the call ends after `secondsLeft` more seconds of silence. |
| `ToolCalled` | The agent called a `ClientTool.event` tool, such as one that shows something on screen. |
| `Interrupted` | The user cut the agent off. |
| `Paused` / `Resumed` | A pause started or ended. |
| `CallEnded` | Always last, exactly once. |

New event types may be added in minor releases, so keep a `default` branch. Events the SDK doesn't know are ignored.

`CallEnded.reason` is the agent's reason when it gave one: `endCall`, `idleTimeout`, `maxDuration`, `pauseTimeout`, `noJoin`, `userLeft` or `error`. When the agent doesn't, it is `userLeft` after `hangUp()`, and `disconnected` when the connection dropped. A reason this version doesn't know is `unknown`, with the agent's value in `rawReason`.

## Client tools

`ClientTool(name, handler)` answers a tool the agent waits for. The handler gets the tool's arguments and returns its answer: a string goes to the agent as it is, any other JSON value as JSON text, with no wrapper, so the portal can save parts of it by path (such as `cart.id`). Arguments can include values the portal adds from the tool's settings, not only what the model chose. Throw `ClientToolException('message')` to fail the call with a message the model can act on (it sees the first 500 characters, so keep tokens, internal addresses and stack traces out of it). Any other error reaches the model only as `Tool "name" failed (ErrorType)`; the full error goes to the app's log. A tool name the app doesn't declare fails at once, and answers are limited to 12 KiB (12,288 bytes).

`ClientTool.event(name)` marks a tool the agent doesn't wait for, such as one that shows something on screen. Its calls arrive as `ToolCalled` events, whether the agent sends them through the client-tool call or as an event. Declare every such tool the app listens for: once the app has any client tool, a name it doesn't declare is refused, and its `ToolCalled` event doesn't arrive.

Only the agent can call client tools. For now, the tools themselves (names, descriptions, parameters) are set up on the agent.

## Microphone and audio

`AudioOptions` sets the microphone:

- `micOnJoin`: `afterOpening` (the default) turns it on when the greeting has finished. If the agent never says so, it turns on `openingTimeout` (30 seconds) after the agent joins. `immediately` turns it on when the call is joined; `manual` leaves it to `call.setMicrophoneEnabled`.
- `noiseSuppression`, `echoCancellation`, `autoGainControl`: the device's audio processing, on by default.
- `speakerphone`: plays the agent on the speaker (the default) rather than the earpiece; a headset still takes priority.

`call.setMicrophoneEnabled(false)` mutes the user, and `true` unmutes.

## License

MIT; see [LICENSE](LICENSE).
