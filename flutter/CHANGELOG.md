# Changelog

## 0.0.1 (unreleased)

First release, for voice calls with agents on Android and iOS.

- `client.agents.sessions.connect(agentId)` opens the microphone, starts a voice session and joins its call. `AgentCall.join(wsUrl:, token:)` joins a session your server started.
- Typed events on `AgentCall.events`: user and agent transcripts, agent state, agent ready, greeting done, silence warning, tool calls, interruptions, pause and resume, and `CallEnded` with its reason. Unknown events are ignored, and events from before the first listener are kept.
- Client tools: the agent's calls are routed by name to your handlers, and the result goes back to the model. A missing handler fails at once; only the agent can call.
- A `ClientTool` with a `description` is defined by the app for the call: `connect` sends it, with its `parameters` and `timeout`.
- `AgentSessionConfig` sets the language, variables, first message, idle timeout and longest pause of a call that `connect` starts.
- `pause()` and `resume()`, with the microphone off in between.
- The microphone turns on after the agent's greeting by default, with a 30-second fallback.
- `hangUp()` leaves the call and ends the session. Each call ends with exactly one `CallEnded`: the agent's reason, else `userLeft` after a hang-up, else `disconnected`.
