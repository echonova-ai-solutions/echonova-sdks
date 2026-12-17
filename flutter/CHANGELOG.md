# Changelog

## 0.0.1 (unreleased)

First release, for voice calls with agents on Android and iOS.

- `client.agents.sessions.connect(agentId)` opens the microphone, starts a voice session and joins its call. `AgentCall.join(wsUrl:, token:)` joins a session your server started.
- Typed events on `AgentCall.events`: user and agent transcripts, agent state, agent ready, greeting done, silence warning, tool calls, interruptions, pause and resume, and `CallEnded` with its reason. Unknown events are ignored, and events from before the first listener are kept.
- Client tools: the agent's calls are routed by name to your handlers, and the result goes back to the model. A missing handler fails at once; only the agent can call.
- User transcripts are accepted only from the agent: a text stream from any other room participant is ignored.
- The microphone turns on after the agent's greeting by default, with a 30-second fallback.
- `hangUp()` leaves the call and ends the session. Each call ends with exactly one `CallEnded`: the agent's reason, else `userLeft` after a hang-up, else `disconnected`.
