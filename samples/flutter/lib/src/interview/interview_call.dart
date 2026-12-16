/// The part of the call SDK the interview screen uses, so tests can swap
/// in a fake call.
library;

import 'package:echonova_ai/echonova_ai.dart';
import 'package:echonova_ai_flutter/echonova_ai_flutter.dart';
import 'package:flutter/foundation.dart';

import '../config.dart';
import '../proxy_auth.dart';

/// Where to start the call: your proxy, how the app signs in to it, and the
/// agent. Editable on the screen, so one build works with any proxy.
@immutable
final class InterviewSettings {
  /// Creates the settings.
  const InterviewSettings({
    required this.proxyUrl,
    required this.demoToken,
    required this.agentId,
  });

  /// The proxy's base URL, such as `http://192.168.1.20:8080/echonova`.
  final String proxyUrl;

  /// DEMO ONLY: the reference proxy's `PROXY_DEMO_TOKEN`.
  final String demoToken;

  /// The agent to call, `agt_…`. The proxy must list it in
  /// `ECHONOVA_AGENT_IDS`.
  final String agentId;
}

/// A call in progress.
abstract interface class InterviewCall {
  /// The call's events; ends after [CallEnded].
  Stream<CallEvent> get events;

  /// Whether the microphone is on.
  bool get isMicrophoneEnabled;

  /// Turns the microphone on or off.
  Future<void> setMicrophoneEnabled(bool enabled);

  /// Leaves the call and ends the session.
  Future<void> hangUp();
}

/// Starts a call.
typedef StartInterviewCall =
    Future<InterviewCall> Function(
      InterviewSettings settings,
      AgentSessionConfig config,
    );

/// [StartInterviewCall] on the EchoNova SDK: checks the settings like the
/// rest of the app (never the EchoNova API itself, never an API key), then
/// connects through the proxy.
Future<InterviewCall> startEchoNovaCall(
  InterviewSettings settings,
  AgentSessionConfig config,
) async {
  final agentId = settings.agentId.trim();
  if (agentId.isEmpty) {
    throw const ConfigException('Enter the agent ID (agt_…) to call.');
  }
  final appConfig = AppConfig.parse(
    proxyUrl: settings.proxyUrl,
    demoToken: settings.demoToken,
    isWeb: kIsWeb,
    platform: defaultTargetPlatform,
    isRelease: kReleaseMode,
  );
  final client = createEchoNovaClient(
    appConfig,
    DemoTokenAuth(appConfig.demoToken),
  );
  try {
    final call = await client.agents.sessions.connect(agentId, config: config);
    return _SdkCall(call, client);
  } on Object {
    client.close();
    rethrow;
  }
}

final class _SdkCall implements InterviewCall {
  _SdkCall(this._call, this._client);

  final AgentCall _call;
  final EchoNova _client;

  @override
  Stream<CallEvent> get events => _call.events;

  @override
  bool get isMicrophoneEnabled => _call.isMicrophoneEnabled;

  @override
  Future<void> setMicrophoneEnabled(bool enabled) =>
      _call.setMicrophoneEnabled(enabled);

  @override
  Future<void> hangUp() async {
    try {
      await _call.hangUp();
    } finally {
      _client.close();
    }
  }
}
