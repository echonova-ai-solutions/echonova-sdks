# Changelog

## 0.0.1 (unreleased)

- Typed call events from the agent: transcripts, agent state, greeting done, silence warning, tool calls, interruptions, pause and resume, and the end of the call with its reason.
- Client tools: the agent's calls are routed by name to your handlers, and your result goes back to the model.
- The microphone turns on after the agent's greeting by default, with a fallback timer.
- Each call ends exactly once.
