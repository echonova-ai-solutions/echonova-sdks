/// Voice calls with EchoNova agents in Flutter apps.
///
/// Builds on `package:echonova_ai`: `client.agents.sessions.connect` starts
/// a session and joins its call, and `AgentCall.join` joins a session your
/// server started. Listen to `AgentCall.events` for what the agent says
/// and does, answer its client tools with your handlers, and pause with
/// `AgentCall.pause`.
library;

export 'src/call.dart' show AgentCall;
export 'src/config.dart';
export 'src/connect.dart' show AgentCalls;
export 'src/events.dart';
