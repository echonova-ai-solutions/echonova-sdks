/// Events of a call: what the agent says and does, and how the call ends.
library;

import 'package:meta/meta.dart';

/// What the agent is doing, from the agent's `lk.agent.state` attribute.
enum AgentState {
  /// The agent is starting up.
  initializing,

  /// The agent is connected but not in a conversation turn.
  idle,

  /// The agent is listening to the user.
  listening,

  /// The agent is preparing a reply.
  thinking,

  /// The agent is speaking.
  speaking,

  /// A state this version of the SDK doesn't know.
  unknown;

  /// Parses the attribute value; `null` when there is none.
  static AgentState? parse(String? value) {
    if (value == null || value.isEmpty) return null;
    for (final state in values) {
      if (state != unknown && state.name == value) return state;
    }
    return unknown;
  }
}

/// Why a call ended.
enum CallEndReason {
  /// The agent ended the call (its end-call tool).
  endCall('end_call'),

  /// The user stayed silent past the idle timeout.
  idleTimeout('idle_timeout'),

  /// The call reached its maximum length.
  maxDuration('max_duration'),

  /// A pause lasted longer than the session allows.
  pauseTimeout('pause_timeout'),

  /// The user never joined the room.
  noJoin('no_join'),

  /// The user left: `AgentCall.hangUp` or leaving the room.
  userLeft('user_left'),

  /// The agent hit an error.
  error('error'),

  /// The connection dropped before the agent said why. Set by the SDK,
  /// never sent by the agent.
  disconnected('disconnected'),

  /// A reason this version of the SDK doesn't know; see
  /// [CallEnded.rawReason].
  unknown('unknown');

  const CallEndReason(this.value);

  /// The value on the wire.
  final String value;

  /// Parses a wire value. Unknown or missing values give [unknown].
  static CallEndReason parse(String? value) {
    for (final reason in values) {
      if (reason != unknown && reason.value == value) return reason;
    }
    return unknown;
  }
}

/// Thrown by `AgentCall.pause` and `AgentCall.resume` when the agent refused,
/// or when its answer was lost. Check `AgentCall.isPaused`: after a lost answer
/// to `pause` the call stays paused, with the microphone off.
class PauseException implements Exception {
  /// Internal: the SDK creates it.
  const PauseException(this.message, {this.disabled = false});

  /// What went wrong.
  final String message;

  /// Whether the session doesn't allow pausing (its longest pause is 0).
  final bool disabled;

  @override
  String toString() => 'PauseException: $message';
}

/// How far a call has got while it starts, in order. `connect` reports
/// every step; `AgentCall.join` starts at [joiningCall].
enum CallProgress {
  /// `connect` was called: opening the microphone and starting the session.
  connecting,

  /// The session exists; joining its call.
  joiningCall,

  /// The agent entered the call.
  agentJoined,

  /// The agent is ready and about to speak (the same moment as [AgentReady]).
  agentReady,
}

/// An event of a call. Switch over the subclasses; new subclasses may be
/// added in minor releases, so keep a default branch.
@immutable
sealed class CallEvent {
  const CallEvent(this.at);

  /// When it happened: the agent's timestamp for agent events, else the
  /// time the SDK saw it.
  final DateTime at;
}

/// What the user said, as the agent transcribed it. Partial transcripts
/// repeat the whole text so far, with the same [segmentId], until
/// [isFinal].
final class UserTranscript extends CallEvent {
  /// Internal: the SDK creates it.
  const UserTranscript(
    super.at, {
    required this.text,
    required this.isFinal,
    required this.segmentId,
  });

  /// The text so far.
  final String text;

  /// Whether this is the segment's last update.
  final bool isFinal;

  /// Stable for the life of one segment; use it as a list key.
  final String segmentId;

  @override
  String toString() =>
      'UserTranscript(segmentId: $segmentId, '
      'isFinal: $isFinal, text: $text)';
}

/// What the agent said. Partial transcripts repeat the whole text so far,
/// with the same [segmentId], until [isFinal].
final class AgentTranscript extends CallEvent {
  /// Internal: the SDK creates it.
  const AgentTranscript(
    super.at, {
    required this.text,
    required this.isFinal,
    required this.segmentId,
  });

  /// The text so far.
  final String text;

  /// Whether this is the segment's last update.
  final bool isFinal;

  /// Stable for the life of one segment; use it as a list key.
  final String segmentId;

  @override
  String toString() =>
      'AgentTranscript(segmentId: $segmentId, '
      'isFinal: $isFinal, text: $text)';
}

/// The agent's state changed.
final class AgentStateChanged extends CallEvent {
  /// Internal: the SDK creates it.
  const AgentStateChanged(super.at, this.state);

  /// The new state.
  final AgentState state;

  @override
  String toString() => 'AgentStateChanged($state)';
}

/// The agent entered the call. It comes once, before [AgentReady].
final class AgentJoined extends CallEvent {
  /// Internal: the SDK creates it.
  const AgentJoined(super.at);

  @override
  String toString() => 'AgentJoined()';
}

/// The agent joined and its session started, before the greeting.
final class AgentReady extends CallEvent {
  /// Internal: the SDK creates it.
  const AgentReady(super.at);

  @override
  String toString() => 'AgentReady()';
}

/// The greeting finished playing, or there was none. With
/// `MicOnJoin.afterOpening` the microphone turns on here.
final class OpeningDone extends CallEvent {
  /// Internal: the SDK creates it.
  const OpeningDone(super.at);

  @override
  String toString() => 'OpeningDone()';
}

/// The agent spoke its idle check-in: the call ends after [secondsLeft]
/// more seconds of silence.
final class SilenceWarning extends CallEvent {
  /// Internal: the SDK creates it.
  const SilenceWarning(super.at, {required this.secondsLeft});

  /// Seconds until the idle timeout; `null` when the agent didn't say.
  final int? secondsLeft;

  @override
  String toString() => 'SilenceWarning(secondsLeft: $secondsLeft)';
}

/// The agent called a tool that expects no response, such as one that
/// shows something on screen.
final class ToolCalled extends CallEvent {
  /// Internal: the SDK creates it.
  const ToolCalled(
    super.at, {
    required this.toolCallId,
    required this.name,
    required this.parameters,
  });

  /// The call's ID.
  final String toolCallId;

  /// The tool's name.
  final String name;

  /// The arguments the model passed.
  final Map<String, Object?> parameters;

  @override
  String toString() => 'ToolCalled(name: $name, toolCallId: $toolCallId)';
}

/// The user cut the agent off.
final class Interrupted extends CallEvent {
  /// Internal: the SDK creates it.
  const Interrupted(super.at);

  @override
  String toString() => 'Interrupted()';
}

/// A pause started; the call ends with [CallEndReason.pauseTimeout] if it
/// lasts longer than [maxPauseSeconds].
final class Paused extends CallEvent {
  /// Internal: the SDK creates it.
  const Paused(super.at, {required this.maxPauseSeconds});

  /// The longest allowed pause; `null` when the agent didn't say.
  final int? maxPauseSeconds;

  @override
  String toString() => 'Paused(maxPauseSeconds: $maxPauseSeconds)';
}

/// The call resumed after a pause.
final class Resumed extends CallEvent {
  /// Internal: the SDK creates it.
  const Resumed(super.at);

  @override
  String toString() => 'Resumed()';
}

/// The call ended. Emitted exactly once per call, always last.
final class CallEnded extends CallEvent {
  /// Internal: the SDK creates it.
  const CallEnded(super.at, {required this.reason, this.rawReason});

  /// Why it ended.
  final CallEndReason reason;

  /// The agent's reason as sent, when the agent sent one. Useful when
  /// [reason] is [CallEndReason.unknown].
  final String? rawReason;

  @override
  String toString() => 'CallEnded($reason)';
}
