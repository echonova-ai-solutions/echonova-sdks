import 'dart:convert';

import 'package:echonova_ai_flutter/echonova_ai_flutter.dart';
import 'package:echonova_ai_flutter/src/protocol/client_tools.dart';
import 'package:echonova_ai_flutter/src/protocol/wire.dart';
import 'package:flutter_test/flutter_test.dart';

String _call(String name, [Map<String, Object?> params = const {}]) =>
    jsonEncode({
      'v': 1,
      'tool_call_id': 'tc_1',
      'name': name,
      'parameters': params,
    });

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
    ClientTool('huge', (_) => 'x' * maxRpcPayloadBytes),
    const ClientTool.event('show_question'),
  ]);

  test('save_answer round-trips', () async {
    final response = await router.handle(
      _call('save_answer', {'question_id': 'q1', 'text': 'Hi'}),
    );
    expect(jsonDecode(response), {
      'result': {'saved': true},
    });
    expect(saved.single, {'question_id': 'q1', 'text': 'Hi'});
  });

  test('a sync handler works', () async {
    expect(jsonDecode(await router.handle(_call('get_next_question'))), {
      'result': {'id': 'q2', 'text': 'Next?'},
    });
  });

  test('a missing handler fails at once with unsupported method', () async {
    await expectLater(
      router.handle(_call('nope')),
      _fails(RpcCodes.unsupportedMethod, contains('nope')),
    );
    await expectLater(
      router.handle(_call('show_question')),
      _fails(RpcCodes.unsupportedMethod),
    );
  });

  test('ClientToolException passes its message', () async {
    await expectLater(
      router.handle(_call('fails')),
      _fails(RpcCodes.applicationError, 'Database is offline'),
    );
  });

  test('another error passes its description', () async {
    await expectLater(
      router.handle(_call('throws')),
      _fails(RpcCodes.applicationError, contains('boom')),
    );
  });

  test('a result that is not JSON fails', () async {
    await expectLater(
      router.handle(_call('not_json')),
      _fails(RpcCodes.applicationError, contains('not JSON')),
    );
  });

  test('a result over 15 KB fails', () async {
    await expectLater(
      router.handle(_call('huge')),
      _fails(RpcCodes.responseTooLarge),
    );
  });

  test('a request over 15 KB fails', () async {
    await expectLater(
      router.handle(_call('save_answer', {'text': 'x' * maxRpcPayloadBytes})),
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
  });

  test('missing parameters become an empty map', () async {
    saved.clear();
    await router.handle(jsonEncode({'v': 1, 'name': 'save_answer'}));
    expect(saved.single, isEmpty);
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

  test('hasHandlers', () {
    expect(router.hasHandlers, isTrue);
    expect(
      ClientToolRouter([const ClientTool.event('show')]).hasHandlers,
      isFalse,
    );
    expect(ClientToolRouter(const []).hasHandlers, isFalse);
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
      ClientToolRouter([ClientTool('Open-Cart_2', (_) => null)]).hasHandlers,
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
