# Moving from your own LiveKit code to `echonova_ai_flutter`

If your Flutter app joins agent calls with its own LiveKit code, this guide moves it to the SDK. The SDK joins the room, opens the microphone at the right moment, turns the agent's messages into typed events, and answers the agent's client tools. Your app keeps its screens and its own logic.

## 1. Dependencies

Remove `livekit_client` and `flutter_webrtc` from your app's `pubspec.yaml`, unless the app uses them for something else. Add the SDK:

```sh
flutter pub add echonova_ai_flutter
```

It brings `livekit_client` (and through it `flutter_webrtc`) and the core package `echonova_ai`. Import only this one:

<!-- snippet: skip (needs Flutter) -->
```dart
import 'package:echonova_ai_flutter/echonova_ai_flutter.dart';
```

Keep your microphone permission setup: `NSMicrophoneUsageDescription` on iOS, `RECORD_AUDIO` on Android. See the [Flutter README](../../flutter/README.md#install).

## 2. Starting the call

Before, your backend started the session with the API key, sent the room token and address to the app, and the app connected a `Room` itself. Pick one of these:

**The app starts the call through your backend.** Your backend forwards the agent session routes with the API key, as the [proxy examples](../../proxy-examples/README.md) do. The app sends the signed-in user's token to your backend:

<!-- snippet: skip (needs Flutter) -->
```dart
final client = EchoNova.proxy(
  baseUrl: Uri.parse('https://your-backend.example/echonova'),
  auth: () async => {'Authorization': 'Bearer ${await signedInUserToken()}'},
);
final call = await client.agents.sessions.connect(agentId);
```

`connect` opens the microphone first (so the permission prompt comes before the session starts), starts a voice session and joins its room. If joining fails, it ends the session.

**Your backend keeps starting the session.** Send the room address and token to the app, as you do now, and join with them:

<!-- snippet: skip (needs Flutter) -->
```dart
final call = await AgentCall.join(wsUrl: wsUrl, token: token, sessionId: sessionId);
```

Delete your `Room` setup, `room.connect` and the listeners on it.

## 3. What you listened to, and what replaces it

| Your LiveKit code | The SDK |
| --- | --- |
| Text streams on the `echonova.events` topic | `call.events`: `AgentReady`, `OpeningDone`, `SilenceWarning`, `ToolCalled`, `Interrupted`, `CallEnded` |
| Text streams on `lk.transcription` | `UserTranscript` and `AgentTranscript` events. Partial updates repeat the whole text with the same `segmentId` until `isFinal`. |
| The agent's `lk.agent.state` attribute | `AgentStateChanged` events, and `call.agentState` |
| The agent participant joining or leaving | `call.agentJoined`; the agent leaving ends the call with one `CallEnded` |
| `RoomEvent.disconnected` | `CallEnded`, with `reason` `disconnected` |

<!-- snippet: skip (needs Flutter) -->
```dart
call.events.listen((event) {
  switch (event) {
    case UserTranscript(:final text, isFinal: true):
      showLine('user', text);
    case AgentTranscript(:final text, isFinal: true):
      showLine('agent', text);
    case SilenceWarning(:final secondsLeft):
      showHint('Still there? The call ends in ${secondsLeft ?? 'a few'} seconds.');
    case CallEnded(:final reason):
      closeCallScreen(reason);
    default:
      break;
  }
});
```

Every call ends with exactly one `CallEnded`, then the stream closes. `reason` is the agent's reason when it gave one (`endCall`, `idleTimeout`, `maxDuration`, `noJoin`, `userLeft`, `error`), else `userLeft` after `hangUp()`, and `disconnected` when the connection dropped. Events that arrive before your first listener are kept for it. Keep a `default` branch: new event types may be added.

The SDK accepts these messages only from the agent. A text stream from anyone else in the room is ignored.

## 4. Client tools

Before, the app registered the `echonova.client_tool` RPC method, read `call_id` and `arguments` from the payload, and sent an answer back. Now each tool is a `ClientTool` with its name, as it is defined on the agent in the dashboard:

<!-- snippet: skip (needs Flutter) -->
```dart
final call = await client.agents.sessions.connect(
  agentId,
  config: AgentSessionConfig(
    clientTools: [
      // The agent waits for the answer.
      ClientTool('save_answer', (params) async {
        await answers.save(params['question_id'], params['text']);
        return {'saved': true};
      }),
      ClientTool('get_next_question', (_) => questions.next()),
      // The agent doesn't wait: these arrive as ToolCalled events.
      const ClientTool.event('show_question'),
      const ClientTool.event('show_reaction'),
    ],
  ),
);
```

- The handler's value goes back to the model as it is: a string as is, any other value as JSON text.
- To tell the model what went wrong, throw `ClientToolException('...')`. Any other error reaches the model only as the tool name and the error type; the details stay in your app's log.
- A call to a tool the app didn't register fails at once, so the agent doesn't wait for it.
- Answers are limited to 12 KiB.
- Declare every event tool the app listens for, then handle it in `call.events` as `ToolCalled(name: 'show_question', :final parameters)`.

The SDK registers the RPC method before it joins, so a tool the agent calls before it speaks is still answered. Delete your own `registerRpcMethod` code.

## 5. Microphone and audio

Before, the app published the microphone itself, often after the agent's greeting. Now `AudioOptions` sets it:

<!-- snippet: skip (needs Flutter) -->
```dart
config: AgentSessionConfig(
  audio: AudioOptions(
    micOnJoin: MicOnJoin.afterOpening, // the default
    noiseSuppression: true,            // the default, also echoCancellation and autoGainControl
    speakerphone: true,                // the default
  ),
),
```

- `MicOnJoin.afterOpening` turns the microphone on when the agent's greeting has finished, so the greeting is never picked up as the user's speech. If the agent never says it finished, it turns on after `openingTimeout` (30 seconds by default).
- `MicOnJoin.immediately` turns it on as soon as the room is joined. `MicOnJoin.manual` leaves it to you.
- `call.setMicrophoneEnabled(false)` mutes it, and `true` turns it back on. After you call it, the SDK no longer turns the microphone on by itself.

## 6. Ending the call

Replace your `room.disconnect()` and the call to your backend that ended the session:

<!-- snippet: skip (needs Flutter) -->
```dart
await call.hangUp();
```

For a call that `connect` started, `hangUp` leaves the room and ends the session. For a call joined with `AgentCall.join`, it leaves the room, and the agent ends the session when it sees the user leave.

## 7. Errors when the call starts

`connect` throws the core SDK's typed errors, so the app can tell a retry apart from "not available now":

| Error | What to show |
| --- | --- |
| `ConcurrencyLimitException` | The agent is busy. Try again after `retryAfter`. |
| `InsufficientBalanceException`, `SpendingLimitException` | Calls are not available right now. Retrying doesn't help. |
| `ServiceUnavailableException`, `APIConnectionException` | A temporary problem. Retrying later may work. |
| `ArgumentError` | A client tool name is invalid. Fix the app. |

See [Errors](errors.md) for the whole list.

## Checklist

- [ ] `livekit_client` and `flutter_webrtc` are gone from the app, unless it uses them elsewhere.
- [ ] The app imports only `echonova_ai_flutter`.
- [ ] No `Room`, `registerRpcMethod` or text stream handler of yours is left for agent calls.
- [ ] Every client tool the agent calls is a `ClientTool` or a `ClientTool.event`.
- [ ] The call screen handles `CallEnded` and closes on it.
