import 'dart:convert';

import 'package:echonova_ai_flutter/echonova_ai_flutter.dart';
import 'package:echonova_ai_flutter/src/protocol/envelope.dart';
import 'package:flutter_test/flutter_test.dart';

final _now = DateTime.utc(2026, 12, 17, 9);

CallEvent? _parse(Object? message) => parseAgentEvent(
  message is String ? message : jsonEncode(message),
  now: () => _now,
);

Map<String, Object?> _event(String type, [Map<String, Object?>? data]) => {
  'v': 1,
  'type': type,
  'ts': '2026-12-17T09:41:03.120Z',
  'data': data ?? <String, Object?>{},
};

void main() {
  group('known events', () {
    test(
      'agent_ready',
      () => expect(_parse(_event('agent_ready')), isA<AgentReady>()),
    );

    test(
      'opening_done',
      () => expect(_parse(_event('opening_done')), isA<OpeningDone>()),
    );

    test('silence_warning', () {
      final e =
          _parse(_event('silence_warning', {'seconds_left': 20}))
              as SilenceWarning;
      expect(e.secondsLeft, 20);
    });

    test('tool_called', () {
      final e =
          _parse(
                _event('tool_called', {
                  'tool_call_id': 'tc_1',
                  'name': 'show_question',
                  'parameters': {'question_id': 'q1'},
                }),
              )
              as ToolCalled;
      expect(e.toolCallId, 'tc_1');
      expect(e.name, 'show_question');
      expect(e.parameters, {'question_id': 'q1'});
    });

    test(
      'interrupted',
      () => expect(_parse(_event('interrupted')), isA<Interrupted>()),
    );

    test('paused and resumed', () {
      final p = _parse(_event('paused', {'max_pause_seconds': 600})) as Paused;
      expect(p.maxPauseSeconds, 600);
      expect(_parse(_event('resumed')), isA<Resumed>());
    });

    for (final reason in CallEndReason.values) {
      if (reason == CallEndReason.unknown) continue;
      test('call_ended ${reason.value}', () {
        final e =
            _parse(_event('call_ended', {'reason': reason.value})) as CallEnded;
        expect(e.reason, reason);
        expect(e.rawReason, reason.value);
      });
    }

    test('call_ended with a new reason keeps the raw value', () {
      final e = _parse(_event('call_ended', {'reason': 'quota'})) as CallEnded;
      expect(e.reason, CallEndReason.unknown);
      expect(e.rawReason, 'quota');
    });

    test('uses the agent timestamp', () {
      expect(
        _parse(_event('interrupted'))!.at,
        DateTime.utc(2026, 12, 17, 9, 41, 3, 120),
      );
    });

    test('falls back to now without a readable timestamp', () {
      expect(_parse({'v': 1, 'type': 'interrupted'})!.at, _now);
      expect(_parse({'v': 1, 'type': 'interrupted', 'ts': 'soon'})!.at, _now);
    });
  });

  group('ignored', () {
    test('unknown type', () => expect(_parse(_event('confetti')), isNull));
    test('bad JSON', () => expect(_parse('{"v":1,'), isNull));
    test('not an object', () => expect(_parse('[1]'), isNull));
    test(
      'other version',
      () => expect(_parse({..._event('interrupted'), 'v': 2}), isNull),
    );
    test('no version', () => expect(_parse({'type': 'interrupted'}), isNull));
    test(
      'tool_called without a name',
      () =>
          expect(_parse(_event('tool_called', {'tool_call_id': 'x'})), isNull),
    );
  });

  test('unknown fields are ignored', () {
    final e = _parse({
      ..._event('silence_warning', {'seconds_left': 5, 'extra': true}),
      'trace': 'abc',
    });
    expect((e! as SilenceWarning).secondsLeft, 5);
  });

  test('a missing or odd data object still parses', () {
    expect(
      _parse({'v': 1, 'type': 'opening_done', 'data': 'x'}),
      isA<OpeningDone>(),
    );
    final w = _parse({'v': 1, 'type': 'silence_warning'}) as SilenceWarning;
    expect(w.secondsLeft, isNull);
  });

  test('agent state values', () {
    expect(AgentState.parse('speaking'), AgentState.speaking);
    expect(AgentState.parse('dancing'), AgentState.unknown);
    expect(AgentState.parse(null), isNull);
    expect(AgentState.parse(''), isNull);
  });
}
