/// Options for a call: client tools and audio.
library;

import 'dart:async';

import 'package:meta/meta.dart';

/// Answers one client tool call. Gets the arguments the model passed and
/// returns any JSON value (maps, lists, strings, numbers, booleans or
/// `null`), which the model gets as the tool's output.
///
/// Throw [ClientToolException] to give the model a message it can act on.
/// Any other error is reported too, as its `toString()`.
typedef ClientToolHandler =
    FutureOr<Object?> Function(Map<String, Object?> parameters);

/// Thrown by a [ClientToolHandler] to fail the call with [message], which
/// the model sees.
class ClientToolException implements Exception {
  /// Creates the exception.
  const ClientToolException(this.message);

  /// The message for the model.
  final String message;

  @override
  String toString() => 'ClientToolException: $message';
}

/// A tool the agent can call in the app.
///
/// For now the tool itself is set up on the agent; the definition fields
/// ([description], [parameters], [expectsResponse], [timeout]) are for a
/// later release, which sends them when the session starts.
@immutable
class ClientTool {
  /// A tool the agent calls and waits for: [handler] answers it.
  const ClientTool(
    this.name,
    ClientToolHandler this.handler, {
    this.description,
    this.parameters,
    this.timeout,
  }) : expectsResponse = true;

  /// A tool the agent calls without waiting, such as one that shows
  /// something on screen. Its calls arrive as `ToolCalled` events.
  const ClientTool.event(this.name, {this.description, this.parameters})
    : handler = null,
      expectsResponse = false,
      timeout = null;

  /// The name the model calls it by: 1 to 64 of `a-z`, `0-9` and `_`.
  final String name;

  /// Answers the calls; `null` for [ClientTool.event] tools.
  final ClientToolHandler? handler;

  /// What the tool does, for the model.
  final String? description;

  /// A JSON Schema of the arguments.
  final Map<String, Object?>? parameters;

  /// Whether the agent waits for an answer.
  final bool expectsResponse;

  /// How long the agent waits for an answer, 1 to 60 seconds.
  final Duration? timeout;

  static final _namePattern = RegExp(r'^[a-z0-9_]{1,64}$');

  /// Throws [ArgumentError] when [name] or [timeout] is out of range.
  void validate() {
    if (!_namePattern.hasMatch(name)) {
      throw ArgumentError.value(
        name,
        'name',
        'must be 1 to 64 of a-z, 0-9 and _',
      );
    }
    final t = timeout;
    if (t != null &&
        (t < const Duration(seconds: 1) || t > const Duration(seconds: 60))) {
      throw ArgumentError.value(t, 'timeout', 'must be 1 to 60 seconds');
    }
  }

  @override
  String toString() => 'ClientTool($name)';
}

/// When the microphone turns on.
enum MicOnJoin {
  /// As soon as the room is joined.
  immediately,

  /// When the agent's greeting has finished playing, so the greeting is
  /// never picked up as the user's speech. If the agent never says the
  /// greeting finished, it turns on after [AudioOptions.openingTimeout].
  afterOpening,

  /// Never by itself: call `AgentCall.setMicrophoneEnabled`.
  manual,
}

/// Microphone options.
@immutable
class AudioOptions {
  /// Creates the options. Every audio processing option is on by default.
  const AudioOptions({
    this.noiseSuppression = true,
    this.echoCancellation = true,
    this.autoGainControl = true,
    this.micOnJoin = MicOnJoin.afterOpening,
    this.openingTimeout = const Duration(seconds: 30),
    this.speakerphone = true,
  });

  /// Device noise suppression, where the platform has it.
  final bool noiseSuppression;

  /// Device echo cancellation, where the platform has it.
  final bool echoCancellation;

  /// Device automatic gain control, where the platform has it.
  final bool autoGainControl;

  /// When the microphone turns on.
  final MicOnJoin micOnJoin;

  /// With [MicOnJoin.afterOpening]: how long after the agent joins to wait
  /// for the greeting to finish before turning the microphone on anyway.
  final Duration openingTimeout;

  /// Plays the agent on the speaker rather than the earpiece. A connected
  /// headset still takes priority. Android and iOS only.
  final bool speakerphone;
}

/// Options for a call.
@immutable
class AgentSessionConfig {
  /// Creates the options.
  const AgentSessionConfig({
    this.clientTools = const [],
    this.audio = const AudioOptions(),
  });

  /// The tools the agent can call in the app.
  final List<ClientTool> clientTools;

  /// Microphone options.
  final AudioOptions audio;
}
