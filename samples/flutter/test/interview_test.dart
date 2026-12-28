// The interview screen on a fake call: start, transcript, question, client
// tools, microphone, hang-up and errors.

import 'dart:async';

import 'package:echonova_ai_flutter/echonova_ai_flutter.dart';
import 'package:echonova_sample/src/interview/interview_call.dart';
import 'package:echonova_sample/src/interview/interview_controller.dart';
import 'package:echonova_sample/src/interview/interview_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fakes.dart';

final _at = DateTime(2026, 12, 17, 9);

void main() {
  late FakeInterviewStarter starter;
  late InterviewController controller;

  setUp(() {
    starter = FakeInterviewStarter();
    controller = InterviewController(
      startCall: starter.call,
      settings: const InterviewSettings(
        proxyUrl: 'http://192.168.1.20:8080/echonova',
        demoToken: 'demo',
        agentId: 'agt_1',
      ),
    );
  });

  tearDown(() => controller.dispose());

  Future<void> pumpPage(WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: InterviewPage(controller: controller)),
      ),
    );
    await tester.pumpAndSettle();
  }

  group('controller', () {
    test('a call shows the transcript, question, state and end', () async {
      await controller.start();
      expect(controller.status, InterviewStatus.live);
      final call = starter.calls.single;
      call
        ..emit(AgentStateChanged(_at, AgentState.speaking))
        ..emit(
          AgentTranscript(_at, text: 'Hello', isFinal: false, segmentId: 'a1'),
        )
        ..emit(
          AgentTranscript(
            _at,
            text: 'Hello Sara',
            isFinal: true,
            segmentId: 'a1',
          ),
        )
        ..emit(
          ToolCalled(
            _at,
            toolCallId: 'tc1',
            name: 'show_question',
            parameters: {
              'question_id': 'q1',
              'text': 'Tell me about yourself.',
            },
          ),
        )
        ..emit(
          UserTranscript(_at, text: 'I am', isFinal: false, segmentId: 'u1'),
        )
        ..emit(SilenceWarning(_at, secondsLeft: 20));
      await Future<void>.delayed(Duration.zero);
      expect(controller.agentState, AgentState.speaking);
      expect(controller.lines.map((l) => (l.fromUser, l.text, l.isFinal)), [
        (false, 'Hello Sara', true),
        (true, 'I am', false),
      ]);
      expect(controller.question!['text'], 'Tell me about yourself.');
      expect(controller.silenceSecondsLeft, 20);
      await call.end(CallEndReason.idleTimeout);
      await Future<void>.delayed(Duration.zero);
      expect(controller.status, InterviewStatus.ended);
      expect(controller.endReason, CallEndReason.idleTimeout);
      expect(controller.eventLog, hasLength(7));
    });

    test('client tools save answers and hand out questions', () async {
      await controller.start();
      final tools = starter.calls.single.tools;
      expect(
        tools.keys,
        containsAll([
          'save_answer',
          'get_next_question',
          'show_question',
          'show_reaction',
        ]),
      );
      expect(tools['show_question']!.expectsResponse, isFalse);
      expect(
        await tools['save_answer']!.handler!({
          'question_id': 'q1',
          'text': 'Hi',
        }),
        {'saved': true},
      );
      expect(controller.answers.single['text'], 'Hi');
      expect(
        await tools['get_next_question']!.handler!({}),
        InterviewController.demoQuestions[0],
      );
      expect(
        await tools['get_next_question']!.handler!({}),
        InterviewController.demoQuestions[1],
      );
    });

    test('hang up ends the call', () async {
      await controller.start();
      await controller.hangUp();
      await Future<void>.delayed(Duration.zero);
      expect(controller.status, InterviewStatus.ended);
      expect(controller.endReason, CallEndReason.userLeft);
    });

    test('leaving while it connects ends the call once it is open', () async {
      starter.gate = Completer<void>();
      final starting = controller.start();
      await controller.hangUp();
      starter.gate!.complete();
      await starting;
      expect(starter.calls.single.hangUps, 1);
      expect(controller.status, InterviewStatus.idle);
      starter.gate = null;
      await controller.start();
      expect(controller.status, InterviewStatus.live);
    });

    test('a start that fails shows why', () async {
      starter.error = ConcurrencyLimitException(
        errorMessage: 'This agent has reached its call limit. Try again later.',
        statusCode: 409,
      );
      await controller.start();
      expect(controller.status, InterviewStatus.idle);
      expect(controller.error, isNotNull);
    });
  });

  group('screen', () {
    testWidgets('start, mute and hang up', (tester) async {
      await pumpPage(tester);
      expect(find.text('Not in a call'), findsOneWidget);
      await tester.tap(find.byKey(const Key('start')));
      await tester.pump();
      expect(starter.settings.single.agentId, 'agt_1');
      final call = starter.calls.single;
      call.emit(AgentStateChanged(_at, AgentState.listening));
      await tester.pump();
      expect(find.text('Agent: listening'), findsOneWidget);
      expect(find.byIcon(Icons.mic_off), findsOneWidget);
      await tester.tap(find.byKey(const Key('mic')));
      await tester.pump();
      expect(call.micEnabled, isTrue);
      expect(find.byIcon(Icons.mic), findsOneWidget);
      await tester.tap(find.byKey(const Key('hangUp')));
      await tester.pumpAndSettle();
      expect(find.text('Call ended: user_left'), findsOneWidget);
      expect(find.text('Start again'), findsOneWidget);
    });

    testWidgets('settings typed on screen are used', (tester) async {
      await pumpPage(tester);
      await tester.tap(find.byKey(const Key('connection')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('agentId')), 'agt_2');
      await tester.tap(find.byKey(const Key('start')));
      await tester.pump();
      expect(starter.settings.single.agentId, 'agt_2');
      expect(
        starter.settings.single.proxyUrl,
        'http://192.168.1.20:8080/echonova',
      );
      await controller.hangUp();
      await tester.pumpAndSettle();
    });
  });

  test(
    'the real starter refuses an empty agent ID and the EchoNova API',
    () async {
      await expectLater(
        startEchoNovaCall(
          const InterviewSettings(
            proxyUrl: 'https://proxy.example',
            demoToken: '',
            agentId: ' ',
          ),
          const AgentSessionConfig(),
        ),
        throwsA(isA<Exception>()),
      );
      await expectLater(
        startEchoNovaCall(
          const InterviewSettings(
            proxyUrl: 'https://api.echonova.ai',
            demoToken: '',
            agentId: 'agt_1',
          ),
          const AgentSessionConfig(),
        ),
        throwsA(isA<Exception>()),
      );
    },
  );
}
