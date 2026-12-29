/// Options for a call: how the session starts, client tools and audio.
library;

import 'dart:async';

import 'package:echonova_ai/echonova_ai.dart'
    show ClientToolParameter, ClientToolSpec, FirstMessage;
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
/// A tool with a [description] is added to the agent for this call: `connect`
/// sends its definition when it starts the session. Without one, the tool must
/// already be saved on the agent, and the app only answers it.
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

  /// The name the model calls it by: 1 to 64 letters, digits, `_` and `-`.
  final String name;

  /// Answers the calls; `null` for [ClientTool.event] tools.
  final ClientToolHandler? handler;

  /// Tells the model when to use the tool. Set it to define the tool here.
  final String? description;

  /// The arguments, at most 20. Needs a [description].
  final List<ClientToolParameter>? parameters;

  /// Whether the agent waits for an answer.
  final bool expectsResponse;

  /// How long the agent waits for an answer, 1 to 60 seconds.
  final Duration? timeout;

  /// What `connect` sends to define the tool, or `null` for a tool that is
  /// saved on the agent.
  ClientToolSpec? get definition => switch (description) {
    final description? => ClientToolSpec(
      name,
      description: description,
      parameters: parameters ?? const [],
      expectsResponse: expectsResponse,
      timeoutSeconds: timeout?.inSeconds,
    ),
    null => null,
  };

  static final _namePattern = RegExp(r'^[A-Za-z0-9_-]{1,64}$');

  /// Throws [ArgumentError] when [name] or [timeout] is out of range, or
  /// [parameters] or [timeout] is set without the [description] that sends
  /// them.
  void validate() {
    if (!_namePattern.hasMatch(name)) {
      throw ArgumentError.value(
        name,
        'name',
        'must be 1 to 64 letters, digits, _ and -',
      );
    }
    if (description == null && (parameters != null || timeout != null)) {
      throw ArgumentError.value(
        name,
        'name',
        'parameters and timeout need a description; without one they are the '
            "ones saved on the agent's tool",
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
///
/// [language], [variables], [firstMessage], [idleTimeout], [maxPause] and the
/// definitions in [clientTools] are set when the session starts, so `connect`
/// sends them. `AgentCall.join` joins a session your server started: set them
/// there. What you leave out keeps the agent's own setting.
@immutable
class AgentSessionConfig {
  /// Creates the options.
  const AgentSessionConfig({
    this.language,
    this.variables,
    this.firstMessage,
    this.idleTimeout,
    this.maxPause,
    this.clientTools = const [],
    this.audio = const AudioOptions(),
  });

  /// The call's language, such as `ar`. One of the agent's voices must speak
  /// it.
  final String? language;

  /// Strings, numbers and booleans for the agent's `{{ variables }}`. Never
  /// put a `secret__` value in an app: set those on your server.
  final Map<String, Object>? variables;

  /// How the agent opens the call.
  final FirstMessage? firstMessage;

  /// How long the user may be silent before the agent ends the call: 30 to
  /// 600 seconds.
  final Duration? idleTimeout;

  /// The longest pause: up to 600 seconds. [Duration.zero] turns pausing off.
  final Duration? maxPause;

  /// The tools the agent can call in the app.
  final List<ClientTool> clientTools;

  /// Microphone options.
  final AudioOptions audio;
}
