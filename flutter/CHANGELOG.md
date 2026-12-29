# Changelog

## 0.0.2 (unreleased)

Needs `echonova_ai` 0.2.0.

- A `ClientTool` with a `description` is defined by the app for the call: `connect` sends it, with its `parameters` and `timeout`.
- `AgentSessionConfig` sets the language, variables, first message, idle timeout and longest pause of a call that `connect` starts.
- Start-up progress: `connect(onProgress:)` and `AgentCall.join(onProgress:)` report `CallProgress.connecting`, `joiningCall`, `agentJoined` and `agentReady`, once each and in order. An error the callback throws is only logged. The `AgentJoined` event comes once when the agent enters the call, before `AgentReady`.
- `pause()` and `resume()`, with the microphone off in between.

## 0.0.1 (unreleased)

First release, for voice calls with agents on Android and iOS.

- One package for the app: it exports everything in `echonova_ai`, so the app imports only `echonova_ai_flutter`. It works with `echonova_ai` 0.0.3 and 0.1.x; 0.1.0 adds the typed busy-agent error (`ConcurrencyLimitException` with `retryAfter`). See [Moving from your own LiveKit code](https://github.com/echonova-ai-solutions/echonova-sdks/blob/main/docs/guides/flutter-from-livekit.md).
- `client.agents.sessions.connect(agentId)` opens the microphone, starts a voice session and joins its call. `AgentCall.join(wsUrl:, token:)` joins a session your server started.
- Typed events on `AgentCall.events`: user and agent transcripts, agent state, agent ready, greeting done, silence warning, tool calls, interruptions, pause and resume, and `CallEnded` with its reason. Unknown events are ignored, and events from before the first listener are kept.
- Client tools: the agent's calls are routed by name to your handlers, and the answer goes back to the model as the handler's value itself (a string as is, any other value as JSON text), with no wrapper. Requests use `call_id` and `arguments`; the first names (`tool_call_id`, `parameters`, `v`) are still read. An unknown tool fails at once with 1404, a failing handler with 1500 (a `ClientToolException` message of at most 500 characters; any other error only as the tool name and error type, with the details in the app's log), an answer over 12 KiB (12,288 bytes) with 1501. Requests are read up to LiveKit's 15 KiB. Only the agent can call, and the handler is registered before the call joins.
- `ClientTool.event` tools are answered through the same call with an empty answer and arrive as `ToolCalled` events; the `tool_called` event still works too. Declare every event tool the app listens for.
- User transcripts are accepted from the agent, or in the user's name with the user's own microphone track: any other text stream is ignored.
- The microphone turns on after the agent's greeting by default, with a 30-second fallback.
- `hangUp()` leaves the call and ends the session. Each call ends with exactly one `CallEnded`: the agent's reason, else `userLeft` after a hang-up, else `disconnected`.
