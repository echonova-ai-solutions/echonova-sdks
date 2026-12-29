/// The interview screen's state: one voice call with an agent, its live
/// transcript, the question on screen, and the app's client tools.
library;

import 'dart:async';
import 'dart:convert';

import 'package:echonova_ai_flutter/echonova_ai_flutter.dart';
import 'package:flutter/foundation.dart';

import '../errors.dart';
import 'interview_call.dart';

/// Where the call is.
enum InterviewStatus {
  /// No call yet.
  idle,

  /// Starting the session and joining it.
  connecting,

  /// Talking to the agent.
  live,

  /// The call is over; see [InterviewController.endReason].
  ended,
}

/// One line of the transcript.
final class TranscriptLine {
  TranscriptLine({
    required this.segmentId,
    required this.fromUser,
    required this.text,
    required this.isFinal,
  });

  /// The transcript segment: partial updates replace the line's text.
  final String segmentId;

  /// Whether the user said it (else the agent).
  final bool fromUser;

  /// The text so far.
  String text;

  /// Whether the text is final.
  bool isFinal;
}

/// Runs one interview call at a time.
class InterviewController extends ChangeNotifier {
  /// Creates the controller.
  InterviewController({
    required this.startCall,
    required this.settings,
    this.questions = demoQuestions,
  });

  /// Starts a call: the SDK, or a fake in tests.
  final StartInterviewCall startCall;

  /// Where the next call starts. Editable on the screen.
  InterviewSettings settings;

  /// The questions `get_next_question` hands out, in order.
  final List<Map<String, String>> questions;

  /// DEMO ONLY: a few questions so the client tools have something to
  /// return. Your app would load its own.
  static const demoQuestions = [
    {'question_id': 'q1', 'text': 'Tell me about yourself.'},
    {'question_id': 'q2', 'text': 'What is a project you are proud of?'},
    {'question_id': 'q3', 'text': 'Where do you see yourself in five years?'},
  ];

  InterviewCall? _call;
  StreamSubscription<CallEvent>? _events;
  Timer? _micPoll;
  int _nextQuestion = 0;
  bool _leaving = false;
  bool _disposed = false;

  /// Where the call is.
  InterviewStatus status = InterviewStatus.idle;

  /// The transcript, oldest first.
  final List<TranscriptLine> lines = [];

  /// What the agent is doing.
  AgentState? agentState;

  /// The question the agent last showed (`show_question`).
  Map<String, Object?>? question;

  /// The reaction the agent last showed (`show_reaction`).
  String? reaction;

  /// Seconds left after the agent's silence warning; cleared when anyone
  /// speaks.
  int? silenceSecondsLeft;

  /// Answers the agent saved with `save_answer`.
  final List<Map<String, Object?>> answers = [];

  /// Every event, newest last, for the event log.
  final List<String> eventLog = [];

  /// Whether the microphone is on.
  bool micOn = false;

  /// Why the call ended.
  CallEndReason? endReason;

  /// Why the call couldn't start.
  String? error;

  /// The client tools the agent can call in the app.
  AgentSessionConfig get callConfig => AgentSessionConfig(
    clientTools: [
      ClientTool('save_answer', _saveAnswer),
      ClientTool('get_next_question', _getNextQuestion),
      const ClientTool.event('show_question'),
      const ClientTool.event('show_reaction'),
    ],
  );

  /// Starts a call with [settings].
  Future<void> start() async {
    if (status == InterviewStatus.connecting ||
        status == InterviewStatus.live) {
      return;
    }
    _reset();
    _leaving = false;
    status = InterviewStatus.connecting;
    notifyListeners();
    final InterviewCall call;
    try {
      call = await startCall(settings, callConfig);
      if (_leaving) {
        // The user left while the call was starting.
        unawaited(call.hangUp());
        if (_disposed) return;
        status = InterviewStatus.idle;
        notifyListeners();
        return;
      }
    } on Object catch (e) {
      if (_disposed) return;
      status = InterviewStatus.idle;
      error = describeError(e);
      notifyListeners();
      return;
    }
    _call = call;
    status = InterviewStatus.live;
    _events = call.events.listen(_onEvent, onDone: _onDone);
    // The SDK turns the microphone on after the greeting; show when it does.
    _micPoll = Timer.periodic(
      const Duration(milliseconds: 500),
      (_) => _refreshMic(),
    );
    notifyListeners();
  }

  /// Leaves the call, or gives up on one that is still connecting.
  Future<void> hangUp() async {
    _leaving = true;
    final call = _call;
    if (call == null) return;
    await call.hangUp();
  }

  /// Mutes or unmutes the user.
  Future<void> toggleMicrophone() async {
    final call = _call;
    if (call == null || status != InterviewStatus.live) return;
    await call.setMicrophoneEnabled(!call.isMicrophoneEnabled);
    _refreshMic();
  }

  void _onEvent(CallEvent event) {
    eventLog.add(_describe(event));
    if (eventLog.length > 200) eventLog.removeAt(0);
    switch (event) {
      case UserTranscript(:final text, :final isFinal, :final segmentId):
        silenceSecondsLeft = null;
        _upsert(segmentId, fromUser: true, text: text, isFinal: isFinal);
      case AgentTranscript(:final text, :final isFinal, :final segmentId):
        _upsert(segmentId, fromUser: false, text: text, isFinal: isFinal);
      case AgentStateChanged(:final state):
        agentState = state;
      case SilenceWarning(:final secondsLeft):
        silenceSecondsLeft = secondsLeft;
      case ToolCalled(name: 'show_question', :final parameters):
        question = parameters;
      case ToolCalled(name: 'show_reaction', :final parameters):
        reaction =
            '${parameters['emoji'] ?? parameters['reaction'] ?? jsonEncode(parameters)}';
      case CallEnded(:final reason):
        endReason = reason;
        status = InterviewStatus.ended;
      default:
        break;
    }
    _refreshMic(notify: false);
    notifyListeners();
  }

  void _onDone() {
    _micPoll?.cancel();
    _micPoll = null;
    if (status == InterviewStatus.live) status = InterviewStatus.ended;
    micOn = false;
    // Frees the call's resources; a no-op after the app hung up.
    unawaited(_call?.hangUp());
    notifyListeners();
  }

  void _upsert(
    String segmentId, {
    required bool fromUser,
    required String text,
    required bool isFinal,
  }) {
    for (final line in lines.reversed) {
      if (line.segmentId == segmentId && line.fromUser == fromUser) {
        line
          ..text = text
          ..isFinal = isFinal;
        return;
      }
    }
    lines.add(
      TranscriptLine(
        segmentId: segmentId,
        fromUser: fromUser,
        text: text,
        isFinal: isFinal,
      ),
    );
  }

  void _refreshMic({bool notify = true}) {
    final on =
        status == InterviewStatus.live && (_call?.isMicrophoneEnabled ?? false);
    if (on == micOn) return;
    micOn = on;
    if (notify) notifyListeners();
  }

  // --- client tools ----------------------------------------------------------

  Object? _saveAnswer(Map<String, Object?> parameters) {
    answers.add(parameters);
    notifyListeners();
    return {'saved': true};
  }

  Object? _getNextQuestion(Map<String, Object?> _) {
    if (_nextQuestion >= questions.length) return {'done': true};
    return questions[_nextQuestion++];
  }

  // ---------------------------------------------------------------------------

  void _reset() {
    lines.clear();
    answers.clear();
    eventLog.clear();
    agentState = null;
    question = null;
    reaction = null;
    silenceSecondsLeft = null;
    endReason = null;
    error = null;
    micOn = false;
    _nextQuestion = 0;
    unawaited(_events?.cancel());
    _events = null;
    _call = null;
  }

  static String _describe(CallEvent event) {
    final t = event.at.toLocal();
    String two(int n) => n.toString().padLeft(2, '0');
    return '${two(t.hour)}:${two(t.minute)}:${two(t.second)} $event';
  }

  @override
  void dispose() {
    _disposed = _leaving = true;
    _micPoll?.cancel();
    unawaited(_events?.cancel());
    unawaited(_call?.hangUp());
    super.dispose();
  }
}
