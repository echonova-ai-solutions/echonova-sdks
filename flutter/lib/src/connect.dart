/// `client.agents.sessions.connect`: start a session and join its call.
library;

import 'dart:async';
import 'dart:developer' as developer;

import 'package:echonova_ai/echonova_ai.dart';
import 'package:meta/meta.dart';

import 'call.dart';
import 'config.dart';
import 'events.dart';
import 'protocol/client_tools.dart';
import 'room/call_room.dart';
import 'room/livekit_room.dart';

/// Voice calls on `client.agents.sessions`.
extension AgentCalls on AgentSessions {
  /// Starts a voice session with agent [agentId] and joins its call.
  ///
  /// In an app, use a client made with `EchoNova.proxy`, so the API key
  /// stays on your server. The microphone is opened first, so the
  /// permission prompt comes before the session starts; [AgentCall.hangUp]
  /// later leaves the call and ends the session.
  ///
  /// [onProgress] is told each [CallProgress] step, once and in order:
  /// [CallProgress.connecting] right away, then the rest as the call
  /// starts, also after this returns. An error it throws is only logged.
  ///
  /// Throws [ArgumentError] for invalid client tools (before anything is
  /// started), an [EchoNovaException] when the session can't be started,
  /// and the platform's error when the microphone can't be opened or the
  /// call can't be joined. If joining fails, the session is ended.
  Future<AgentCall> connect(
    String agentId, {
    AgentSessionConfig config = const AgentSessionConfig(),
    RequestOptions? options,
    OnCallProgress? onProgress,
  }) => connectWithRoom(
    this,
    agentId,
    room: LiveKitCallRoom(),
    config: config,
    options: options,
    onProgress: onProgress,
  );
}

/// Internal: [AgentCalls.connect] with the room passed in. Tests pass a
/// fake room.
@internal
Future<AgentCall> connectWithRoom(
  AgentSessions sessions,
  String agentId, {
  required CallRoom room,
  required AgentSessionConfig config,
  RequestOptions? options,
  DateTime Function()? clock,
  OnCallProgress? onProgress,
}) async {
  ClientToolRouter(config.clientTools); // throws for invalid tools
  reportProgress(onProgress, CallProgress.connecting);
  final definitions = [for (final tool in config.clientTools) ?tool.definition];
  final StartedAgentSession session;
  try {
    if (config.audio.micOnJoin != MicOnJoin.manual) {
      await room.prepareMicrophone(config.audio);
    }
    session = await sessions.start(
      agentId,
      channel: AgentChannel.voice,
      language: config.language,
      variables: config.variables,
      firstMessage: config.firstMessage,
      idleTimeoutSeconds: config.idleTimeout?.inSeconds,
      maxPauseSeconds: config.maxPause?.inSeconds,
      clientTools: definitions.isEmpty ? null : definitions,
      options: options,
    );
  } on Object {
    await room.dispose();
    rethrow;
  }

  Future<void> endSession() async {
    await sessions.end(agentId, session.id);
  }

  final wsUrl = session.wsUrl;
  if (wsUrl == null || wsUrl.isEmpty) {
    await _endQuietly(endSession);
    await room.dispose();
    throw StateError(
      'The API started session ${session.id} without a room address',
    );
  }
  try {
    return await AgentCall.start(
      room: room,
      wsUrl: wsUrl,
      token: session.token,
      sessionId: session.id,
      endSession: endSession,
      config: config,
      clock: clock,
      onProgress: onProgress,
    );
  } on Object {
    await _endQuietly(endSession);
    rethrow;
  }
}

Future<void> _endQuietly(Future<void> Function() endSession) async {
  try {
    await endSession();
  } on Object catch (e) {
    developer.log(
      'Ending the session failed: $e',
      name: 'echonova.call',
      level: 900,
    );
  }
}
