/// Voice calls with EchoNova agents in Flutter apps.
///
/// Builds on `package:echonova_ai`: `client.agents.sessions.connect` starts
/// a session and joins its call, and `AgentCall.join` joins a session your
/// server started. Listen to `AgentCall.events` for what the agent says
/// and does, and answer its client tools with your handlers.
library;

// The core SDK comes with this package: an app imports only this one.
export 'package:echonova_ai/echonova_ai.dart';
export 'src/call.dart' show AgentCall;
export 'src/config.dart';
export 'src/connect.dart' show AgentCalls;
export 'src/events.dart';
