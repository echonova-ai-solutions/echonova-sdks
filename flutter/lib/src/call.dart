/// A voice call with an agent.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:developer' as developer;

import 'package:meta/meta.dart';

import 'config.dart';
import 'events.dart';
import 'protocol/client_tools.dart';
import 'protocol/end_once.dart';
import 'protocol/envelope.dart';
import 'protocol/mic_gate.dart';
import 'protocol/transcripts.dart';
import 'protocol/wire.dart';
import 'room/call_room.dart';
import 'room/livekit_room.dart';

/// Ends the session on the API; `null` when the app didn't start it.
typedef EndSession = Future<void> Function();

/// Told each [CallProgress] step while a call starts.
typedef OnCallProgress = void Function(CallProgress step);

/// Internal: tells [onProgress] about [step]. An error the app's callback
/// throws is logged, never passed on: a progress screen bug must not drop
/// the call.
@internal
void reportProgress(OnCallProgress? onProgress, CallProgress step) {
  if (onProgress == null) return;
  try {
    onProgress(step);
  } on Object catch (e) {
    developer.log(
      'The onProgress callback threw for ${step.name}: $e',
      name: 'echonova.call',
    );
  }
}

/// A voice call with an agent: started by `AgentSessions.connect`, or
/// joined with [AgentCall.join] from a session your server started.
///
/// Listen to [events] for what the agent says and does. The call ends
/// with exactly one [CallEnded] event, then [events] closes.
class AgentCall {
  AgentCall._({
    required CallRoom room,
    required AgentSessionConfig config,
    required this.sessionId,
    required EndSession? endSession,
    required DateTime Function() clock,
    required OnCallProgress? onProgress,
  }) : _room = room,
       _config = config,
       _endSession = endSession,
       _clock = clock,
       _onProgress = onProgress,
       _tools = ClientToolRouter(config.clientTools) {
    _gate = MicGate(
      mode: config.audio.micOnJoin,
      openingTimeout: config.audio.openingTimeout,
      // In turn with pauses, so a pause never misses a microphone being turned on.
      enable: () => unawaited(_inTurn(_enableMic)),
      onFallback: () => _log(
        'The agent did not say its greeting finished within '
        '${config.audio.openingTimeout.inSeconds} s; turning the microphone on.',
      ),
    );
  }

  /// Joins a session your server started, with its room address and token
  /// (from `StartedAgentSession.wsUrl` and `.token`).
  ///
  /// [hangUp] then only leaves the room; the agent ends the session when it
  /// sees the user leave.
  ///
  /// [onProgress] is told each step from [CallProgress.joiningCall] on,
  /// once and in order, also after this returns.
  ///
  /// Throws [ArgumentError] for invalid client tools, and the platform's
  /// error when the microphone can't be opened or the room can't be joined.
  static Future<AgentCall> join({
    required String wsUrl,
    required String token,
    String? sessionId,
    AgentSessionConfig config = const AgentSessionConfig(),
    OnCallProgress? onProgress,
  }) => start(
    room: LiveKitCallRoom(),
    wsUrl: wsUrl,
    token: token,
    sessionId: sessionId,
    config: config,
    onProgress: onProgress,
  );

  /// Internal: joins [room]. Tests pass a fake room.
  @internal
  static Future<AgentCall> start({
    required CallRoom room,
    required String wsUrl,
    required String token,
    required AgentSessionConfig config,
    String? sessionId,
    EndSession? endSession,
    DateTime Function()? clock,
    OnCallProgress? onProgress,
  }) async {
    final call = AgentCall._(
      room: room,
      config: config,
      sessionId: sessionId,
      endSession: endSession,
      clock: clock ?? DateTime.now,
      onProgress: onProgress,
    );
    try {
      await call._join(wsUrl, token);
    } on Object {
      await call._abandon();
      rethrow;
    }
    return call;
  }

  final CallRoom _room;
  final AgentSessionConfig _config;
  final EndSession? _endSession;
  final DateTime Function() _clock;
  final OnCallProgress? _onProgress;
  CallProgress? _progress;
  final ClientToolRouter _tools;
  late final MicGate _gate;
  final _end = EndOnce();
  final _transcripts = TranscriptAssembler();
  StreamSubscription<RoomSignal>? _signals;
  String? _agentIdentity;
  AgentState? _agentState;
  Future<void>? _hangUp;
  bool _closing = false;
  bool _paused = false;
  // What the microphone was last set to. LiveKit reads it as off while it
  // publishes the track again after a reconnect.
  bool _micOn = false;
  // Whether the microphone turns on when the pause ends.
  bool _micAfterPause = false;
  // The pause or resume whose answer never came: the agent may have done it.
  String? _unanswered;
  Future<void> _pauseQueue = Future.value();

  late final _events = StreamController<CallEvent>.broadcast(
    onListen: _flushPending,
  );
  final List<CallEvent> _pending = [];

  /// The session's ID, when known.
  final String? sessionId;

  /// The call's events. Events from before the first listener are kept and
  /// delivered to it, so none are missed between joining and listening.
  Stream<CallEvent> get events => _events.stream;

  /// What the agent is doing; `null` until it says.
  AgentState? get agentState => _agentState;

  /// Whether the agent is in the room.
  bool get agentJoined => _agentIdentity != null;

  /// Whether the microphone is on.
  bool get isMicrophoneEnabled => _room.isMicrophoneEnabled;

  /// Whether the call is paused.
  bool get isPaused => _paused;

  /// The end of the call, once it has ended.
  CallEnded? get ended => _end.ended;

  /// Turns the microphone on or off. From the first call on, the app decides:
  /// [MicOnJoin] no longer turns it on by itself. During a pause it stays off,
  /// and this sets what it is after the pause.
  Future<void> setMicrophoneEnabled(bool enabled) {
    _gate.close();
    return _inTurn(() async {
      if (_end.ended != null) return;
      if (_paused) {
        _micAfterPause = enabled;
        return;
      }
      await _setMic(enabled);
    });
  }

  Future<void> _setMic(bool on) async {
    await _room.setMicrophoneEnabled(on, _config.audio);
    _micOn = on;
  }

  /// Pauses the call: the agent stops talking and listening, and the
  /// microphone turns off. Does nothing when the call is already paused.
  ///
  /// The call ends with [CallEndReason.pauseTimeout] when the pause lasts
  /// longer than the session allows; [Paused.maxPauseSeconds] says how long
  /// that is. Paused time counts as call time.
  ///
  /// Throws [PauseException] when the agent can't pause. When its answer was
  /// lost, the agent may have paused, so [isPaused] stays true and the
  /// microphone stays off: [resume], or call this again.
  Future<void> pause() => _inTurn(_doPause);

  /// Ends a pause: the microphone is what it was before, and the agent
  /// welcomes the user back. It always asks the agent, so a pause whose
  /// answer was lost can still be ended.
  ///
  /// Throws [PauseException] when the agent can't resume; the call is then
  /// still paused. When only its answer was lost, the pause ends once the
  /// agent says it resumed. Any other error means that the pause is over
  /// but the microphone could not be turned back on.
  Future<void> resume() => _inTurn(_doResume);

  /// Runs pauses, resumes and microphone changes one after the other.
  Future<void> _inTurn(Future<void> Function() action) {
    final result = _pauseQueue.then((_) => action());
    _pauseQueue = result.then((_) {}, onError: (Object _) {});
    return result;
  }

  Future<void> _doPause() async {
    if (_paused && _unanswered == null) return;
    if (!_paused) {
      _micAfterPause = _micOn;
      _paused = true;
      _unanswered = null; // a resume from before this pause
    }
    try {
      // Off first, so nothing said while the agent stops is lost on it.
      if (_micOn) await _setMic(false);
      await _askAgent(pauseMethod, alreadyDone: PauseErrors.alreadyPaused);
    } on Object {
      if (_unanswered == null) await _leavePause();
      rethrow;
    }
  }

  Future<void> _doResume() async {
    // Not paused here, but the agent may be: the answer to a pause can be lost.
    await _askAgent(resumeMethod, alreadyDone: PauseErrors.notPaused);
    if (_endPause()) await _setMic(true);
  }

  Future<void> _leavePause() async {
    if (_endPause()) await _enableMic();
  }

  /// Whether the microphone has to be turned back on.
  bool _endPause() {
    final restoreMic = _paused && _micAfterPause;
    _paused = false;
    _micAfterPause = false;
    return restoreMic;
  }

  /// The agent's event stands in for the answer to [method] that was lost.
  /// The event of an answered request, which can come late, changes nothing.
  void _answeredByEvent(String method) {
    unawaited(
      _inTurn(() async {
        if (_unanswered != method) return;
        _unanswered = null;
        if (method == resumeMethod) await _leavePause();
      }),
    );
  }

  Future<void> _askAgent(String method, {required String alreadyDone}) async {
    final agent = _agentIdentity;
    if (_end.ended != null || agent == null) {
      throw const PauseException('The agent is not in the call');
    }
    final before = _unanswered;
    _unanswered = method;
    try {
      await _room.performRpc(
        agent,
        method,
        jsonEncode(const {'v': protocolVersion}),
      );
      _unanswered = null;
    } on RoomRpcException catch (e) {
      if (PauseErrors.unanswered.contains(e.code)) {
        throw PauseException('The agent did not answer: ${e.message}');
      }
      // Never sent, so an earlier request can still be the open one.
      final notSent = e.code == PauseErrors.notSent && _end.ended == null;
      _unanswered = notSent ? before : null;
      if (e.message == alreadyDone) return;
      throw PauseException(
        'The agent refused: ${e.message} (${e.code})',
        disabled: e.message == PauseErrors.disabled,
      );
    }
  }

  /// Leaves the call and, when the app started the session, ends it.
  /// Emits [CallEnded] with [CallEndReason.userLeft] unless the call had
  /// already ended. Safe to call more than once.
  ///
  /// Ending the session on the API is best effort: if that fails, the
  /// agent still ends the session when it sees the user leave.
  Future<void> hangUp() => _hangUp ??= () {
    _closing = true;
    return _doHangUp();
  }();

  Future<void> _doHangUp() async {
    final alreadyEnded = _end.ended != null;
    _end.hangingUp();
    _gate.close();
    try {
      await _room.disconnect();
    } on Object catch (e) {
      _log('Leaving the room failed: $e');
    }
    _finish(_end.disconnected(_clock()));
    final endSession = _endSession;
    if (endSession != null && !alreadyEnded) {
      try {
        await endSession();
      } on Object catch (e) {
        _log('Ending the session failed: $e');
      }
    }
    await _dispose();
  }

  Future<void> _join(String wsUrl, String token) async {
    _report(CallProgress.joiningCall);
    final audio = _config.audio;
    if (audio.micOnJoin != MicOnJoin.manual) {
      await _room.prepareMicrophone(audio);
    }
    await _room.setSpeakerphone(audio.speakerphone);
    _room
      ..registerTextStreamHandler(eventsTopic, _onEventStream)
      ..registerTextStreamHandler(transcriptionTopic, _onTranscriptStream);
    // Registered before joining: a workflow step can call a tool before the
    // agent speaks.
    if (_tools.hasTools) {
      _room.registerRpcMethod(clientToolMethod, _onToolCall);
    }
    _signals = _room.signals.listen(_onSignal);
    await _room.connect(wsUrl, token);
    _gate.roomJoined();
    for (final member in _room.members) {
      if (member.isAgent) _agentArrived(member);
    }
  }

  void _onSignal(RoomSignal signal) {
    switch (signal) {
      case MemberJoined(:final member) when member.isAgent:
        _agentArrived(member);
      case MemberAttributesChanged(:final member)
          when member.identity == _agentIdentity:
        _updateAgentState(member.attributes);
      case MemberLeft(:final identity) when identity == _agentIdentity:
        // The agent left without saying why: the call is over.
        unawaited(_closeAfterEnd(_end.disconnected(_clock())));
      case RoomDisconnected():
        unawaited(_closeAfterEnd(_end.disconnected(_clock())));
      default:
        break;
    }
  }

  void _agentArrived(RoomMember member) {
    if (_agentIdentity != null) return;
    _agentIdentity = member.identity;
    _emit(AgentJoined(_clock()));
    _report(CallProgress.agentJoined);
    _gate.agentJoined();
    _updateAgentState(member.attributes);
  }

  // Each step once, in order, and none once the call is ending.
  void _report(CallProgress step) {
    if (_closing || _end.ended != null) return;
    final last = _progress;
    if (last != null && step.index <= last.index) return;
    _progress = step;
    reportProgress(_onProgress, step);
  }

  void _updateAgentState(Map<String, String> attributes) {
    final state = AgentState.parse(attributes[agentStateAttribute]);
    if (state == null || state == _agentState) return;
    _agentState = state;
    _emit(AgentStateChanged(_clock(), state));
  }

  bool _fromAgent(String identity) =>
      identity == _agentIdentity ||
      _room.members.any((m) => m.isAgent && m.identity == identity);

  void _onEventStream(IncomingTextStream stream) {
    if (!_fromAgent(stream.senderIdentity)) return;
    // The agent can speak before its join signal arrives: count it as joined.
    if (_agentIdentity == null) {
      for (final member in _room.members) {
        if (member.isAgent && member.identity == stream.senderIdentity) {
          _agentArrived(member);
          break;
        }
      }
    }
    unawaited(() async {
      final String text;
      try {
        text = await stream.chunks.join();
      } on Object catch (e) {
        _log('An agent event could not be read: $e');
        return;
      }
      final event = parseAgentEvent(text, now: _clock);
      if (event != null) _onAgentEvent(event);
    }());
  }

  void _onAgentEvent(CallEvent event) {
    switch (event) {
      case AgentReady():
        _report(CallProgress.agentReady);
        _emit(event);
      case OpeningDone():
        _gate.openingDone();
        _emit(event);
      case Paused():
        _answeredByEvent(pauseMethod);
        _emit(event);
      case Resumed():
        _answeredByEvent(resumeMethod);
        _emit(event);
      case CallEnded():
        unawaited(_closeAfterEnd(_end.agentEnded(event)));
      default:
        _emit(event);
    }
  }

  void _onTranscriptStream(IncomingTextStream stream) {
    final track = stream.attributes[transcribedTrackAttribute];
    final fromUser = track != null && _room.localTrackIds.contains(track);
    // The agent publishes both sides of the call. Its own speech comes in its name; the user's
    // speech comes in the user's name, naming the user's track. Anything else is dropped: another
    // participant, or the user's name without one of the user's own tracks.
    final fromAgent = _fromAgent(stream.senderIdentity);
    final forUser = stream.senderIdentity == _room.localIdentity && fromUser;
    if (!fromAgent && !forUser) return;
    final segmentId = stream.attributes[segmentIdAttribute] ?? stream.id;
    final isFinal = parseFinalFlag(
      stream.attributes[transcriptionFinalAttribute],
    );
    stream.chunks.listen(
      (text) {
        final event = _transcripts.onChunk(
          streamId: stream.id,
          segmentId: segmentId,
          fromUser: fromUser,
          text: text,
          at: _clock(),
        );
        if (event != null) _emit(event);
      },
      onDone: () {
        final event = _transcripts.onStreamDone(
          streamId: stream.id,
          segmentId: segmentId,
          fromUser: fromUser,
          isFinal: isFinal,
          at: _clock(),
        );
        if (event != null) _emit(event);
      },
      onError: (Object e) => _log('A transcript could not be read: $e'),
      cancelOnError: true,
    );
  }

  Future<String> _onToolCall(RpcRequest request) async {
    if (!_fromAgent(request.callerIdentity)) {
      throw const RoomRpcException(
        RpcCodes.applicationError,
        'Only the agent can call client tools',
      );
    }
    try {
      switch (await _tools.handle(request.payload)) {
        case ToolAnswer(:final text):
          return text;
        case ToolEventCall(:final call):
          _emit(
            ToolCalled(
              _clock(),
              toolCallId: call.callId,
              name: call.name,
              parameters: call.arguments,
            ),
          );
          return '';
      }
    } on ToolCallFailure catch (f) {
      throw RoomRpcException(f.code, f.message);
    }
  }

  Future<void> _enableMic() async {
    if (_end.ended != null) return;
    if (_paused) {
      _micAfterPause = true;
      return;
    }
    try {
      await _setMic(true);
    } on Object catch (e) {
      _log('The microphone could not be turned on: $e');
    }
  }

  /// The call ended (if [event] is not null): emit it, then leave the room.
  Future<void> _closeAfterEnd(CallEnded? event) async {
    if (event == null) return;
    _gate.close();
    _finish(event);
    if (_closing) return;
    _closing = true;
    _hangUp = () async {
      try {
        await _room.disconnect();
      } on Object catch (e) {
        _log('Leaving the room failed: $e');
      }
      await _dispose();
    }();
  }

  void _finish(CallEnded? event) {
    if (event == null) return;
    _paused = false;
    _unanswered = null;
    _emit(event);
    if (_events.hasListener) unawaited(_events.close());
  }

  void _emit(CallEvent event) {
    if (_events.isClosed) return;
    if (_events.hasListener) {
      _events.add(event);
    } else {
      _pending.add(event);
    }
  }

  void _flushPending() {
    final pending = List.of(_pending);
    _pending.clear();
    for (final event in pending) {
      _events.add(event);
    }
    if (_end.ended != null) unawaited(_events.close());
  }

  Future<void> _dispose() async {
    _gate.close();
    await _signals?.cancel();
    _signals = null;
    await _room.dispose();
  }

  Future<void> _abandon() async {
    _gate.close();
    try {
      await _room.disconnect();
    } on Object {
      // Joining failed; leaving is best effort.
    }
    await _dispose();
  }

  static void _log(String message) =>
      developer.log(message, name: 'echonova.call', level: 900);
}
