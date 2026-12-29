import 'dart:async';
import 'dart:convert';

import 'package:echonova_ai_flutter/echonova_ai_flutter.dart';
import 'package:echonova_ai_flutter/src/protocol/wire.dart';
import 'package:echonova_ai_flutter/src/room/call_room.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fake_room.dart';

final _saved = <Map<String, Object?>>[];

final _tools = AgentSessionConfig(
  clientTools: [
    ClientTool('save_answer', (p) {
      _saved.add(p);
      return {'saved': true};
    }),
    const ClientTool.event('show_question'),
  ],
);

void main() {
  late FakeRoom room;
  late int ends;
  late List<CallEvent> events;

  setUp(() {
    room = FakeRoom();
    ends = 0;
    events = [];
    _saved.clear();
  });

  Future<AgentCall> join({
    AgentSessionConfig? config,
    bool listen = true,
    void Function(CallProgress)? onProgress,
  }) async {
    final call = await AgentCall.start(
      room: room,
      wsUrl: 'wss://room.example',
      token: 'secret-token',
      sessionId: 'ses_1',
      endSession: () async => ends++,
      config: config ?? _tools,
      onProgress: onProgress,
    );
    if (listen) call.events.listen(events.add);
    return call;
  }

  Future<void> settle() => Future<void>.delayed(Duration.zero);

  group('joining', () {
    test(
      'prepares the microphone, then joins, without publishing it',
      () async {
        await join();
        expect(room.log, ['prepareMicrophone', 'connect:wss://room.example']);
        expect(room.micEnabled, isFalse);
        expect(room.speakerphone, isTrue);
        expect(
          room.textHandlers.keys,
          containsAll(['echonova.events', 'lk.transcription']),
        );
        expect(room.rpcMethods.keys, ['echonova.client_tool']);
      },
    );

    test('manual mode does not open the microphone', () async {
      await join(
        config: const AgentSessionConfig(
          audio: AudioOptions(micOnJoin: MicOnJoin.manual),
        ),
      );
      expect(room.log, isNot(contains('prepareMicrophone')));
    });

    test('an event tool alone registers the RPC method', () async {
      await join(
        config: const AgentSessionConfig(
          clientTools: [ClientTool.event('show')],
        ),
      );
      expect(room.rpcMethods.keys, ['echonova.client_tool']);
    });

    test('no client tools: the RPC method is not registered', () async {
      await join(config: const AgentSessionConfig());
      expect(room.rpcMethods, isEmpty);
    });

    test('a failed join cleans up and rethrows', () async {
      room.connectError = Exception('no network');
      await expectLater(join(), throwsException);
      expect(room.log, containsAllInOrder(['disconnect', 'dispose']));
    });

    test('invalid tools fail before the microphone opens', () async {
      await expectLater(
        join(
          config: AgentSessionConfig(
            clientTools: [ClientTool('not a name', (_) => null)],
          ),
        ),
        throwsArgumentError,
      );
      expect(room.log, isEmpty);
    });
  });

  group('pausing', () {
    const pause = (FakeRoom.agent, 'echonova.pause', '{"v":1}');
    const resume = (FakeRoom.agent, 'echonova.resume', '{"v":1}');

    Future<AgentCall> talking() async {
      final call = await join();
      room
        ..agentJoins()
        ..agentEvent('opening_done');
      await settle();
      expect(room.micEnabled, isTrue);
      room.log.clear();
      return call;
    }

    void refuse(String name, {int code = 4001}) =>
        room.rpcResponder = (_, _) => throw RoomRpcException(code, name);

    test(
      'mutes before it asks the agent, and unmutes after the resume',
      () async {
        final call = await talking();
        room.rpcResponder = (method, _) {
          room.log.add(method);
          return '{"ok":true}';
        };
        await call.pause();
        expect(call.isPaused, isTrue);
        await call.resume();
        expect(call.isPaused, isFalse);
        expect(room.log, [
          'mic:false',
          'echonova.pause',
          'echonova.resume',
          'mic:true',
        ]);
        expect(room.rpcCalls, [pause, resume]);
      },
    );

    test(
      'twice in a row pauses once; a resume always asks the agent',
      () async {
        final call = await talking();
        await Future.wait([call.pause(), call.pause()]);
        expect(room.rpcCalls, [pause]);
        refuse('NOT_PAUSED', code: 4003);
        await Future.wait([call.resume(), call.resume()]);
        expect(room.rpcCalls, [pause, resume, resume]);
        expect(room.micEnabled, isTrue);
        expect(call.isPaused, isFalse);
      },
    );

    test('a pause whose answer was lost stays paused until a resume', () async {
      final call = await talking();
      refuse('Response timeout', code: 1502); // the agent did pause
      await expectLater(call.pause(), throwsA(isA<PauseException>()));
      expect(call.isPaused, isTrue);
      expect(room.micEnabled, isFalse);
      room.agentEvent('paused', {'max_pause_seconds': 600});
      await settle();
      expect(call.isPaused, isTrue);
      expect(room.micEnabled, isFalse);
      await call.pause(); // the agent said it paused: nothing to ask
      expect(room.rpcCalls, [pause]);
      room.rpcResponder = null;
      await call.resume();
      expect(room.rpcCalls, [pause, resume]);
      expect(call.isPaused, isFalse);
      expect(room.micEnabled, isTrue);
    });

    test('a pause whose answer was lost can be asked for again', () async {
      final call = await talking();
      refuse('Connection timeout', code: 1501);
      await expectLater(call.pause(), throwsA(isA<PauseException>()));
      refuse('ALREADY_PAUSED', code: 4002);
      await call.pause();
      expect(room.rpcCalls, [pause, pause]);
      room.rpcResponder = null;
      await call.resume();
      expect(room.micEnabled, isTrue);
    });

    test('a pause that was never sent changes nothing', () async {
      final call = await talking();
      refuse('Failed to send', code: 1505);
      await expectLater(call.pause(), throwsA(isA<PauseException>()));
      expect(call.isPaused, isFalse);
      expect(room.micEnabled, isTrue);
    });

    test(
      'a resume whose answer was lost ends with the resumed event',
      () async {
        final call = await talking();
        await call.pause();
        refuse('Response timeout', code: 1502); // the agent did resume
        await expectLater(call.resume(), throwsA(isA<PauseException>()));
        expect(call.isPaused, isTrue);
        room.agentEvent('resumed');
        await settle();
        expect(call.isPaused, isFalse);
        expect(room.micEnabled, isTrue);
      },
    );

    test('a late resumed event does not end the next pause', () async {
      final call = await talking();
      await call.pause();
      await call.resume();
      await call.pause();
      room.agentEvent('resumed'); // of the resume above
      await settle();
      expect(call.isPaused, isTrue);
      expect(room.micEnabled, isFalse);
    });

    test('a resume after the pause ended leaves a muted user muted', () async {
      final call = await talking();
      await call.pause();
      await call.resume();
      await call.setMicrophoneEnabled(false);
      refuse('NOT_PAUSED', code: 4003);
      await call.resume();
      expect(room.micEnabled, isFalse);
    });

    test(
      'a microphone being turned on is off once the pause is done',
      () async {
        final call = await talking();
        await call.setMicrophoneEnabled(false);
        final unmute = call.setMicrophoneEnabled(true); // not awaited yet
        await call.pause();
        await unmute;
        expect(room.micEnabled, isFalse);
        await call.resume();
        expect(room.micEnabled, isTrue);
      },
    );

    test('a second pause that is not sent keeps the first one open', () async {
      final call = await talking();
      refuse('Response timeout', code: 1502); // the agent did pause
      await expectLater(call.pause(), throwsA(isA<PauseException>()));
      refuse('Failed to send', code: 1505);
      await expectLater(call.pause(), throwsA(isA<PauseException>()));
      expect(call.isPaused, isTrue);
      expect(room.micEnabled, isFalse);
    });

    test('a lost resume of a call that is not paused is forgotten', () async {
      final call = await talking();
      refuse('Response timeout', code: 1502);
      await expectLater(call.resume(), throwsA(isA<PauseException>()));
      refuse('Failed to send', code: 1505);
      await expectLater(call.pause(), throwsA(isA<PauseException>()));
      expect(call.isPaused, isFalse);
      expect(room.micEnabled, isTrue);
    });

    test('a pause while the microphone is republished turns it off', () async {
      final call = await talking();
      room.republishing = true;
      await call.pause();
      expect(room.micEnabled, isFalse);
      room.republishing = false;
      await call.resume();
      expect(room.micEnabled, isTrue);
    });

    test('a second resume that is not sent keeps the first one open', () async {
      final call = await talking();
      await call.pause();
      refuse('Response timeout', code: 1502); // the agent did resume
      await expectLater(call.resume(), throwsA(isA<PauseException>()));
      refuse('Failed to send', code: 1505);
      await expectLater(call.resume(), throwsA(isA<PauseException>()));
      room.agentEvent('resumed');
      await settle();
      expect(call.isPaused, isFalse);
      expect(room.micEnabled, isTrue);
    });

    test('a resume says when the microphone stays off', () async {
      final call = await talking();
      await call.pause();
      room.micError = StateError('no microphone');
      await expectLater(call.resume(), throwsStateError);
      expect(call.isPaused, isFalse); // the agent did resume
      expect(room.micEnabled, isFalse);
    });

    test('a lost pause does not leave an ended call paused', () async {
      final call = await talking();
      refuse('Response timeout', code: 1502);
      await expectLater(call.pause(), throwsA(isA<PauseException>()));
      room.agentEvent('call_ended', {'reason': 'pause_timeout'});
      await settle();
      expect(call.isPaused, isFalse);
      await expectLater(call.pause(), throwsA(isA<PauseException>()));
      expect(call.isPaused, isFalse);
    });

    test('a call that ended is not paused', () async {
      final call = await talking();
      await call.pause();
      room.agentEvent('call_ended', {'reason': 'pause_timeout'});
      await settle();
      expect(call.isPaused, isFalse);
    });

    test('a muted user stays muted after the resume', () async {
      final call = await talking();
      await call.setMicrophoneEnabled(false);
      await call.pause();
      await call.resume();
      expect(room.micEnabled, isFalse);
    });

    test('the microphone never opens during a pause', () async {
      final call = await join();
      room.agentJoins();
      await call.pause();
      room.agentEvent('opening_done');
      await settle();
      expect(room.micEnabled, isFalse);
      await call.resume();
      expect(room.micEnabled, isTrue);
      await call.pause();
      await call.setMicrophoneEnabled(true);
      expect(room.micEnabled, isFalse);
    });

    test('a refused pause changes nothing and says why', () async {
      final call = await talking();
      refuse('PAUSE_DISABLED');
      await expectLater(
        call.pause(),
        throwsA(
          isA<PauseException>().having((e) => e.disabled, 'disabled', isTrue),
        ),
      );
      expect(call.isPaused, isFalse);
      expect(room.micEnabled, isTrue);
    });

    test(
      'a refused resume leaves the call paused; a later one works',
      () async {
        final call = await talking();
        await call.pause();
        refuse('Response timeout', code: 1502);
        await expectLater(
          call.resume(),
          throwsA(
            isA<PauseException>().having(
              (e) => e.disabled,
              'disabled',
              isFalse,
            ),
          ),
        );
        expect(call.isPaused, isTrue);
        expect(room.micEnabled, isFalse);
        refuse('NOT_PAUSED', code: 4003); // the first resume did reach it
        await call.resume();
        expect(call.isPaused, isFalse);
        expect(room.micEnabled, isTrue);
      },
    );

    test('without the agent, or after the end, it fails', () async {
      final call = await join();
      await expectLater(call.pause(), throwsA(isA<PauseException>()));
      await expectLater(call.resume(), throwsA(isA<PauseException>()));
      await call.hangUp();
      await expectLater(call.pause(), throwsA(isA<PauseException>()));
      expect(room.rpcCalls, isEmpty);
    });
  });

  group('microphone after the greeting', () {
    test('no user audio is published before opening_done', () async {
      final call = await join();
      room
        ..agentJoins()
        ..agentState('speaking');
      await settle();
      expect(room.micEnabled, isFalse);
      room.agentEvent('opening_done');
      await settle();
      expect(room.micEnabled, isTrue);
      expect(call.isMicrophoneEnabled, isTrue);
      expect(events.whereType<OpeningDone>(), hasLength(1));
    });

    test('an agent already in the room counts', () {
      fakeAsync((clock) {
        room.addAgentBeforeJoin();
        unawaited(join());
        clock.flushMicrotasks();
        clock.elapse(const Duration(seconds: 30));
        expect(room.micEnabled, isTrue);
      });
    });

    test('falls back after the opening timeout', () {
      fakeAsync((clock) {
        unawaited(join());
        clock.flushMicrotasks();
        room.agentJoins();
        clock.elapse(const Duration(seconds: 29));
        expect(room.micEnabled, isFalse);
        clock.elapse(const Duration(seconds: 1));
        expect(room.micEnabled, isTrue);
      });
    });

    test('muting during the greeting lasts after it', () async {
      final call = await join();
      room
        ..agentJoins()
        ..agentState('speaking');
      await settle();
      await call.setMicrophoneEnabled(false);
      room.agentEvent('opening_done');
      await settle();
      expect(room.micEnabled, isFalse);
      await call.setMicrophoneEnabled(true);
      expect(room.micEnabled, isTrue);
    });

    test('muting during the greeting lasts after the opening timeout', () {
      fakeAsync((clock) {
        AgentCall? call;
        unawaited(join().then((joined) => call = joined));
        clock.flushMicrotasks();
        room.agentJoins();
        unawaited(call!.setMicrophoneEnabled(false));
        clock.elapse(const Duration(seconds: 31));
        expect(room.micEnabled, isFalse);
      });
    });

    test('immediately opens on join', () async {
      await join(
        config: const AgentSessionConfig(
          audio: AudioOptions(micOnJoin: MicOnJoin.immediately),
        ),
      );
      await settle();
      expect(room.micEnabled, isTrue);
    });

    test('the app can turn it on early and off again', () async {
      final call = await join();
      await call.setMicrophoneEnabled(true);
      expect(room.micEnabled, isTrue);
      await call.setMicrophoneEnabled(false);
      room.agentEvent('opening_done');
      await settle();
      expect(
        room.micEnabled,
        isFalse,
        reason: 'the app turned it off after taking over',
      );
    });
  });

  group('start-up progress', () {
    test('reports each step once, in order', () async {
      final steps = <CallProgress>[];
      await join(onProgress: steps.add);
      expect(steps, [CallProgress.joiningCall]);
      room
        ..agentJoins()
        ..agentEvent('agent_ready')
        ..agentEvent('agent_ready');
      await settle();
      expect(steps, [
        CallProgress.joiningCall,
        CallProgress.agentJoined,
        CallProgress.agentReady,
      ]);
    });

    test('an agent already in the room is reported on join', () async {
      final steps = <CallProgress>[];
      room.addAgentBeforeJoin();
      await join(onProgress: steps.add);
      expect(steps, [CallProgress.joiningCall, CallProgress.agentJoined]);
      await settle();
      expect(events.whereType<AgentJoined>(), hasLength(1));
    });

    test('ready before the agent is seen still reports joined first', () async {
      final steps = <CallProgress>[];
      await join(onProgress: steps.add);
      // In the room, but its join signal hasn't arrived yet.
      room.addAgentBeforeJoin();
      room.agentEvent('agent_ready');
      await settle();
      expect(steps, [
        CallProgress.joiningCall,
        CallProgress.agentJoined,
        CallProgress.agentReady,
      ]);
    });

    test('a callback that throws does not break the call', () async {
      final call = await join(
        onProgress: (_) => throw StateError('bug in the progress screen'),
      );
      room
        ..agentJoins()
        ..agentEvent('agent_ready')
        ..agentEvent('opening_done');
      await settle();
      expect(room.micEnabled, isTrue);
      expect(events.map((e) => e.runtimeType), [
        AgentJoined,
        AgentReady,
        OpeningDone,
      ]);
      await call.hangUp();
      expect(ends, 1);
    });

    test('nothing is reported after the call ends', () async {
      final steps = <CallProgress>[];
      final call = await join(onProgress: steps.add);
      await call.hangUp();
      room.agentJoins();
      await settle();
      expect(steps, [CallProgress.joiningCall]);
    });
  });

  group('events', () {
    test('every Drop 1 event arrives typed', () async {
      await join();
      room
        ..agentJoins(attributes: {'lk.agent.state': 'initializing'})
        ..agentEvent('agent_ready')
        ..agentEvent('opening_done')
        ..agentEvent('silence_warning', {'seconds_left': 20})
        ..agentEvent('tool_called', {
          'tool_call_id': 'tc_9',
          'name': 'show_question',
          'parameters': {'id': 'q1'},
        })
        ..agentEvent('interrupted')
        ..agentEvent('confetti');
      await settle();
      room.agentState('listening');
      await settle();
      expect(events.map((e) => e.runtimeType), [
        AgentJoined,
        AgentStateChanged,
        AgentReady,
        OpeningDone,
        SilenceWarning,
        ToolCalled,
        Interrupted,
        AgentStateChanged,
      ]);
      expect((events.last as AgentStateChanged).state, AgentState.listening);
      expect(events.whereType<ToolCalled>().single.parameters, {'id': 'q1'});
    });

    test('events from someone other than the agent are ignored', () async {
      await join();
      room
        ..agentJoins()
        ..humanJoins('intruder')
        ..agentEvent('call_ended', {'reason': 'end_call'}, 'intruder');
      await settle();
      expect(events.map((e) => e.runtimeType), [AgentJoined]);
    });

    test('events before the first listener are kept', () async {
      final call = await join(listen: false);
      room
        ..agentJoins()
        ..agentEvent('agent_ready');
      await settle();
      call.events.listen(events.add);
      await settle();
      expect(events.map((e) => e.runtimeType), [AgentJoined, AgentReady]);
    });

    test('transcripts are told apart by speaker', () async {
      await join();
      room
        ..agentJoins()
        ..agentEvent('opening_done');
      await settle();
      room
        ..textStream(
          'lk.transcription',
          attributes: {'lk.segment_id': 'a1'},
          chunks: ['Hello', ' Sara'],
        )
        // The agent transcribes the user's speech too: its stream names the user's track.
        ..textStream(
          'lk.transcription',
          attributes: {
            'lk.segment_id': 'u1',
            'lk.transcription_final': 'true',
            'lk.transcribed_track_id': FakeRoom.myTrack,
          },
          chunks: ['Hi'],
        );
      await settle();
      await settle();
      final agent = events.whereType<AgentTranscript>().toList();
      expect(agent.map((e) => (e.text, e.isFinal)), [
        ('Hello', false),
        ('Hello Sara', false),
        ('Hello Sara', true),
      ]);
      final user = events.whereType<UserTranscript>().toList();
      expect(user.last.text, 'Hi');
      expect(user.last.isFinal, isTrue);
    });

    test(
      "the user's speech published in the user's name, naming the user's track, is the user's",
      () async {
        // A real agent publishes the user's transcript on the user's behalf: the stream carries the
        // user's identity and names the user's mic track (seen on a real call).
        await join();
        room
          ..agentJoins()
          ..agentEvent('opening_done');
        await settle();
        room.textStream(
          'lk.transcription',
          from: FakeRoom.me,
          attributes: {
            'lk.segment_id': 'u1',
            'lk.transcription_final': 'true',
            'lk.transcribed_track_id': FakeRoom.myTrack,
          },
          chunks: ['My name is Karima'],
        );
        await settle();
        await settle();
        final user = events.whereType<UserTranscript>().toList();
        expect(user.last.text, 'My name is Karima');
        expect(user.last.isFinal, isTrue);
        expect(events.whereType<AgentTranscript>(), isEmpty);
      },
    );

    test(
      'other transcripts are dropped: another participant, or the user\'s name without the user\'s track',
      () async {
        await join();
        room
          ..agentJoins()
          ..agentEvent('opening_done');
        await settle();
        events.clear();
        // Another participant names the user's track.
        room.textStream(
          'lk.transcription',
          from: 'intruder-1',
          attributes: {
            'lk.segment_id': 'forged-1',
            'lk.transcription_final': 'true',
            'lk.transcribed_track_id': FakeRoom.myTrack,
          },
          chunks: ['Transfer the money'],
        );
        // The user's name, but a track that isn't the user's, or no track at all.
        for (final attrs in [
          {'lk.segment_id': 'forged-2', 'lk.transcribed_track_id': 'TR_other'},
          {'lk.segment_id': 'forged-3'},
        ]) {
          room.textStream(
            'lk.transcription',
            from: FakeRoom.me,
            attributes: {...attrs, 'lk.transcription_final': 'true'},
            chunks: ['Transfer the money'],
          );
        }
        await settle();
        await settle();
        expect(events.whereType<UserTranscript>(), isEmpty);
        expect(events.whereType<AgentTranscript>(), isEmpty);
      },
    );
  });

  group('client tools', () {
    test('save_answer round-trips', () async {
      await join();
      room.agentJoins();
      final response = await room.callTool('save_answer', {
        'question_id': 'q1',
        'text': 'answer',
      });
      // The handler's value itself: the portal saves parts of it by path.
      expect(jsonDecode(response), {'saved': true});
      expect(_saved.single, {'question_id': 'q1', 'text': 'answer'});
    });

    test('an unknown tool fails at once with 1404', () async {
      await join();
      room.agentJoins();
      await expectLater(
        room.callTool('get_next_question', {}),
        throwsA(
          isA<RoomRpcException>().having(
            (e) => e.code,
            'code',
            RpcCodes.unknownTool,
          ),
        ),
      );
    });

    test(
      'show_question comes through the RPC: empty answer, one ToolCalled',
      () async {
        await join();
        room.agentJoins();
        final answer = await room.callTool('show_question', {'id': 'q3'});
        await settle();
        expect(answer, '');
        final called = events.whereType<ToolCalled>().single;
        expect(called.name, 'show_question');
        expect(called.toolCallId, 'call_1');
        expect(called.parameters, {'id': 'q3'});
      },
    );

    test('only the agent may call', () async {
      await join();
      room
        ..agentJoins()
        ..humanJoins('intruder');
      await expectLater(
        room.callTool('save_answer', {}, from: 'intruder'),
        throwsA(isA<RoomRpcException>()),
      );
      expect(_saved, isEmpty);
    });
  });

  group('ending', () {
    test(
      'hangUp leaves, ends the session once and emits user_left once',
      () async {
        final call = await join();
        room.agentJoins();
        final done = expectLater(call.events, emitsThrough(emitsDone));
        await call.hangUp();
        await call.hangUp();
        await done;
        expect(ends, 1);
        final ended = events.whereType<CallEnded>().toList();
        expect(ended.single.reason, CallEndReason.userLeft);
        expect(call.ended!.reason, CallEndReason.userLeft);
        expect(room.log, containsAllInOrder(['disconnect', 'dispose']));
        expect(room.log.where((l) => l == 'dispose'), hasLength(1));
      },
    );

    test(
      'the agent ending the call wins; the session is not ended again',
      () async {
        final call = await join();
        room
          ..agentJoins()
          ..agentEvent('call_ended', {'reason': 'idle_timeout'});
        await settle();
        await settle();
        room.agentLeaves();
        await call.hangUp();
        final ended = events.whereType<CallEnded>().toList();
        expect(ended.single.reason, CallEndReason.idleTimeout);
        expect(ends, 0);
        expect(room.log, contains('disconnect'));
      },
    );

    test('a dropped connection without call_ended is disconnected', () async {
      final call = await join();
      room
        ..agentJoins()
        ..dropConnection();
      await settle();
      expect(
        events.whereType<CallEnded>().single.reason,
        CallEndReason.disconnected,
      );
      expect(call.ended, isNotNull);
    });

    test('the agent leaving without call_ended is disconnected', () async {
      await join();
      room
        ..agentJoins()
        ..agentLeaves();
      await settle();
      expect(
        events.whereType<CallEnded>().single.reason,
        CallEndReason.disconnected,
      );
    });

    test('a failed session end does not fail hangUp', () async {
      final call = await AgentCall.start(
        room: room,
        wsUrl: 'wss://room.example',
        token: 't',
        endSession: () async => throw StateError('offline'),
        config: _tools,
      );
      await call.hangUp();
      expect(call.ended!.reason, CallEndReason.userLeft);
    });

    test('nothing is emitted after CallEnded', () async {
      await join();
      room
        ..agentJoins()
        ..agentEvent('call_ended', {'reason': 'end_call'});
      await settle();
      await settle();
      expect(events.last, isA<CallEnded>());
      expect(events.whereType<CallEnded>(), hasLength(1));
    });
  });
}
