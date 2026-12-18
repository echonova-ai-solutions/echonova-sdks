import 'dart:convert';

import 'package:echonova_ai_flutter/echonova_ai_flutter.dart';
import 'package:echonova_ai_flutter/src/protocol/client_tools.dart';
import 'package:echonova_ai_flutter/src/protocol/wire.dart';
import 'package:flutter_test/flutter_test.dart';

String _call(String name, [Map<String, Object?> args = const {}]) =>
    jsonEncode({'call_id': 'call_1', 'name': name, 'arguments': args});

// The first format, which the agent still sends next to the new names.
String _oldCall(String name, [Map<String, Object?> params = const {}]) =>
    jsonEncode({
      'v': 1,
      'tool_call_id': 'tc_1',
      'name': name,
      'parameters': params,
    });

Future<String> _answer(ClientToolRouter router, String payload) async =>
    switch (await router.handle(payload)) {
      ToolAnswer(:final text) => text,
      ToolEventCall() => throw StateError('an event call, not an answer'),
    };

Matcher _fails(int code, [Object? message]) => throwsA(
  isA<ToolCallFailure>()
      .having((f) => f.code, 'code', code)
      .having((f) => f.message, 'message', message ?? anything),
);

void main() {
  final saved = <Map<String, Object?>>[];
  final router = ClientToolRouter([
    ClientTool('save_answer', (p) async {
      saved.add(p);
      return {'saved': true};
    }),
    ClientTool('get_next_question', (_) => {'id': 'q2', 'text': 'Next?'}),
    ClientTool(
      'fails',
      (_) => throw const ClientToolException('Database is offline'),
    ),
    ClientTool('throws', (_) => throw StateError('boom')),
    ClientTool('not_json', (_) => DateTime(2026)),
    ClientTool('huge', (_) => 'x' * (maxRpcPayloadBytes + 1)),
    ClientTool('text', (_) => 'plain words'),
    ClientTool('nothing', (_) => null),
    const ClientTool.event('show_question'),
  ]);

  for (final (label, call) in [('new', _call), ('first', _oldCall)]) {
    test('save_answer round-trips in the $label format, unwrapped', () async {
      saved.clear();
      final response = await _answer(
        router,
        call('save_answer', {'question_id': 'q1', 'text': 'Hi'}),
      );
      // The handler's value itself, with no {"result": …} wrapper.
      expect(jsonDecode(response), {'saved': true});
      expect(saved.single, {'question_id': 'q1', 'text': 'Hi'});
    });
  }

  test('the new names win when both are sent', () async {
    saved.clear();
    await _answer(
      router,
      jsonEncode({
        'v': 1,
        'call_id': 'call_1',
        'tool_call_id': 'tc_1',
        'name': 'save_answer',
        'arguments': {'text': 'new'},
        'parameters': {'text': 'old'},
      }),
    );
    expect(saved.single, {'text': 'new'});
  });

  test('a string answer goes as is, and null as an empty answer', () async {
    expect(await _answer(router, _call('text')), 'plain words');
    expect(await _answer(router, _call('nothing')), '');
  });

  test('an event tool comes through the RPC as an event call', () async {
    final outcome = await router.handle(_call('show_question', {'id': 'q3'}));
    expect(outcome, isA<ToolEventCall>());
    final call = (outcome as ToolEventCall).call;
    expect(call.callId, 'call_1');
    expect(call.name, 'show_question');
    expect(call.arguments, {'id': 'q3'});
  });

  test('an event tool sent in the first format reads its id too', () async {
    final outcome = await router.handle(_oldCall('show_question'));
    expect((outcome as ToolEventCall).call.callId, 'tc_1');
  });

  test('a sync handler works', () async {
    expect(jsonDecode(await _answer(router, _call('get_next_question'))), {
      'id': 'q2',
      'text': 'Next?',
    });
  });

  test('an unknown tool fails at once with 1404', () async {
    await expectLater(
      router.handle(_call('nope')),
      _fails(RpcCodes.unknownTool, contains('nope')),
    );
  });

  test('ClientToolException passes its message', () async {
    await expectLater(
      router.handle(_call('fails')),
      _fails(RpcCodes.applicationError, 'Database is offline'),
    );
  });

  test('another error sends only the tool and the error type', () async {
    // StateError('boom') stands in for an error whose text holds hosts or
    // tokens: the model must not see it.
    await expectLater(
      router.handle(_call('throws')),
      _fails(
        RpcCodes.applicationError,
        allOf('Tool "throws" failed (StateError)', isNot(contains('boom'))),
      ),
    );
  });

  test('a result that is not JSON fails', () async {
    await expectLater(
      router.handle(_call('not_json')),
      _fails(RpcCodes.applicationError, contains('not JSON')),
    );
  });

  test(
    'an answer over 12 KiB fails with 1501, never "Connection timeout"',
    () async {
      await expectLater(
        router.handle(_call('huge')),
        _fails(RpcCodes.responseTooLarge, isNot('Connection timeout')),
      );
    },
  );

  test('an answer of exactly 12 KiB passes', () async {
    final r = ClientToolRouter([ClientTool('edge', (_) => 'x' * 12288)]);
    expect((await _answer(r, _call('edge'))).length, 12288);
  });

  test('a request with both names up to 15 KiB is read', () async {
    // The agent keeps its own part under 12 KiB and adds the first names
    // while the whole request fits LiveKit's 15 KiB.
    saved.clear();
    final text = 'x' * 7000;
    final both = jsonEncode({
      'v': 1,
      'call_id': 'call_1',
      'tool_call_id': 'call_1',
      'name': 'save_answer',
      'arguments': {'text': text},
      'parameters': {'text': text},
    });
    expect(utf8.encode(both).length, greaterThan(maxRpcPayloadBytes));
    expect(utf8.encode(both).length, lessThanOrEqualTo(maxRpcRequestBytes));
    expect(jsonDecode(await _answer(router, both)), {'saved': true});
    expect(saved.single, {'text': text});
  });

  test('a request over the 15 KiB LiveKit limit fails', () async {
    await expectLater(
      router.handle(_call('save_answer', {'text': 'x' * maxRpcRequestBytes})),
      _fails(RpcCodes.requestTooLarge),
    );
  });

  test('bad requests fail', () async {
    await expectLater(router.handle('nope'), _fails(RpcCodes.applicationError));
    await expectLater(
      router.handle(jsonEncode({'v': 2, 'name': 'save_answer'})),
      _fails(RpcCodes.applicationError),
    );
    await expectLater(
      router.handle(jsonEncode({'v': 1})),
      _fails(RpcCodes.applicationError),
    );
    await expectLater(
      router.handle(jsonEncode(['save_answer'])),
      _fails(RpcCodes.applicationError),
    );
  });

  test('missing arguments become an empty map', () async {
    saved.clear();
    await _answer(router, jsonEncode({'name': 'save_answer'}));
    await _answer(router, jsonEncode({'v': 1, 'name': 'save_answer'}));
    expect(saved, [isEmpty, isEmpty]);
  });

  test('long messages are cut', () async {
    final r = ClientToolRouter([
      ClientTool('long', (_) => throw ClientToolException('e' * 2000)),
    ]);
    await expectLater(
      r.handle(_call('long')),
      _fails(
        RpcCodes.applicationError,
        hasLength(ClientToolRouter.maxMessageLength),
      ),
    );
  });

  test('hasTools: an event tool alone is enough to answer the RPC', () {
    expect(router.hasTools, isTrue);
    expect(ClientToolRouter([const ClientTool.event('show')]).hasTools, isTrue);
    expect(ClientToolRouter(const []).hasTools, isFalse);
  });

  test('invalid tools are rejected', () {
    expect(
      () => ClientToolRouter([ClientTool('not a name', (_) => null)]),
      throwsArgumentError,
    );
    expect(
      () => ClientToolRouter([ClientTool('a' * 65, (_) => null)]),
      throwsArgumentError,
    );
    expect(
      () => ClientToolRouter([
        ClientTool(
          't',
          (_) => null,
          description: 'd',
          timeout: const Duration(seconds: 61),
        ),
      ]),
      throwsArgumentError,
    );
    // Settings without a description would be dropped: the tool is the agent's.
    expect(
      () => ClientToolRouter([
        ClientTool('t', (_) => null, timeout: const Duration(seconds: 5)),
      ]),
      throwsArgumentError,
    );
    expect(
      () => ClientToolRouter([
        ClientTool('t', (_) => null, parameters: const []),
      ]),
      throwsArgumentError,
    );
    expect(
      ClientToolRouter([ClientTool('Open-Cart_2', (_) => null)]).hasTools,
      isTrue,
    );
    expect(
      () => ClientToolRouter([
        ClientTool('t', (_) => null),
        const ClientTool.event('t'),
      ]),
      throwsArgumentError,
    );
  });
}
