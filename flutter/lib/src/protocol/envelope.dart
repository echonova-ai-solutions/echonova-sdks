/// Parses the agent's events: `{"v":1, "type", "ts", "data"}`.
library;

import 'dart:convert';

import '../events.dart';
import 'tool_call.dart';
import 'wire.dart';

/// Parses one message from the events topic. Returns `null` for anything
/// to ignore: bad JSON, another payload version, an unknown type, or a
/// known type without its required data. Unknown fields are ignored.
///
/// [now] gives the time for events whose `ts` is missing or unreadable.
CallEvent? parseAgentEvent(String message, {required DateTime Function() now}) {
  final Object? decoded;
  try {
    decoded = jsonDecode(message);
  } on FormatException {
    return null;
  }
  if (decoded is! Map<String, Object?>) return null;
  if (decoded['v'] != protocolVersion) return null;
  final type = decoded['type'];
  if (type is! String) return null;
  final rawData = decoded['data'];
  final data = rawData is Map<String, Object?>
      ? rawData
      : const <String, Object?>{};
  final at = _time(decoded['ts']) ?? now();

  switch (type) {
    case 'agent_ready':
      return AgentReady(at);
    case 'opening_done':
      return OpeningDone(at);
    case 'silence_warning':
      return SilenceWarning(at, secondsLeft: _int(data['seconds_left']));
    case 'tool_called':
      final call = readToolCall(data);
      if (call == null) return null;
      return ToolCalled(
        at,
        toolCallId: call.callId,
        name: call.name,
        parameters: call.arguments,
      );
    case 'interrupted':
      return Interrupted(at);
    case 'paused':
      return Paused(at, maxPauseSeconds: _int(data['max_pause_seconds']));
    case 'resumed':
      return Resumed(at);
    case 'call_ended':
      final raw = data['reason'];
      final rawReason = raw is String ? raw : null;
      return CallEnded(
        at,
        reason: CallEndReason.parse(rawReason),
        rawReason: rawReason,
      );
    default:
      return null;
  }
}

DateTime? _time(Object? value) =>
    value is String ? DateTime.tryParse(value) : null;

int? _int(Object? value) => switch (value) {
  final int i => i,
  final double d when d.isFinite => d.round(),
  _ => null,
};
