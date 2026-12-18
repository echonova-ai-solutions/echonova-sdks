import 'dart:convert';

import 'package:echonova_ai_flutter/echonova_ai_flutter.dart';
import 'package:echonova_ai_flutter/src/connect.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'fake_room.dart';

void main() {
  late FakeRoom room;
  late List<http.Request> requests;
  late Map<String, Object?> startBody;

  setUp(() {
    room = FakeRoom();
    requests = [];
    startBody = {
      'id': 'ses_1',
      'agentId': 'agt_1',
      'channel': 'voice',
      'status': 'active',
      'token': 'secret-token',
      'wsUrl': 'wss://room.example',
    };
  });

  EchoNova client() => EchoNova.proxy(
    baseUrl: Uri.parse('https://proxy.example'),
    auth: () => {'Authorization': 'Bearer user'},
    maxRetries: 0,
    httpClient: MockClient((request) async {
      requests.add(request);
      final body = request.url.path.endsWith('/end')
          ? {...startBody, 'status': 'ended', 'token': null}
          : startBody;
      final envelope = {
        'data': body,
        'success': true,
        'statusCode': 200,
        'errorMessage': null,
      };
      return http.Response(
        jsonEncode(envelope),
        200,
        headers: {'content-type': 'application/json'},
      );
    }),
  );

  Future<AgentCall> connect({
    AgentSessionConfig config = const AgentSessionConfig(),
    void Function(CallProgress)? onProgress,
  }) => connectWithRoom(
    client().agents.sessions,
    'agt_1',
    room: room,
    config: config,
    onProgress: onProgress,
  );

  test(
    'opens the microphone, starts a voice session, then joins its room',
    () async {
      final call = await connect();
      expect(room.log.first, 'prepareMicrophone');
      final start = requests.single;
      expect(start.method, 'POST');
      expect(start.url.path, '/v1/agents/agt_1/sessions');
      expect(jsonDecode(start.body), {'channel': 'voice'});
      expect(room.log, contains('connect:wss://room.example'));
      expect(call.sessionId, 'ses_1');
    },
  );

  test('sends how the session starts and the tools the app defines', () async {
    await connect(
      config: AgentSessionConfig(
        language: 'ar',
        variables: const {'name': 'Sara'},
        firstMessage: const FirstMessage.preset('resume'),
        idleTimeout: const Duration(minutes: 2),
        maxPause: Duration.zero,
        clientTools: [
          ClientTool(
            'save_answer',
            (_) => null,
            description: 'Saves the answer',
            parameters: const [
              ClientToolParameter('text', required: true),
              ClientToolParameter(
                'mood',
                type: ClientToolParameterType.oneOf,
                enumValues: ['good', 'bad'],
              ),
              ClientToolParameter.fixed('source', 'app'),
            ],
            timeout: const Duration(seconds: 5),
          ),
          const ClientTool.event('show', description: 'Shows the question'),
          ClientTool('saved_on_the_agent', (_) => null),
        ],
      ),
    );
    expect(jsonDecode(requests.single.body), {
      'channel': 'voice',
      'language': 'ar',
      'variables': {'name': 'Sara'},
      'first_message': {'type': 'preset', 'key': 'resume'},
      'idle_timeout_seconds': 120,
      'max_pause_seconds': 0,
      'client_tools': [
        {
          'name': 'save_answer',
          'description': 'Saves the answer',
          'parameters': [
            {'name': 'text', 'type': 'string', 'required': true},
            {
              'name': 'mood',
              'type': 'enum',
              'enum_values': ['good', 'bad'],
            },
            {'name': 'source', 'type': 'string', 'value': 'app'},
          ],
          'expects_response': true,
          'timeout_seconds': 5,
        },
        {
          'name': 'show',
          'description': 'Shows the question',
          'expects_response': false,
        },
      ],
    });
    expect(requests.single.headers['idempotency-key'], isNotNull);
  });

  test('hangUp ends the session', () async {
    final call = await connect();
    await call.hangUp();
    expect(requests.map((r) => r.url.path), [
      '/v1/agents/agt_1/sessions',
      '/v1/agents/agt_1/sessions/ses_1/end',
    ]);
  });

  test('a failed join ends the session', () async {
    room.connectError = Exception('no network');
    await expectLater(connect(), throwsException);
    expect(requests.last.url.path, '/v1/agents/agt_1/sessions/ses_1/end');
  });

  test('a denied microphone starts nothing', () async {
    room.prepareError = Exception('permission denied');
    await expectLater(connect(), throwsException);
    expect(requests, isEmpty);
    expect(room.log, contains('dispose'));
  });

  test('invalid tools start nothing', () async {
    await expectLater(
      connect(
        config: AgentSessionConfig(
          clientTools: [ClientTool('not a name', (_) => null)],
        ),
      ),
      throwsArgumentError,
    );
    expect(requests, isEmpty);
  });

  test('a session without a room address is ended', () async {
    startBody.remove('wsUrl');
    await expectLater(connect(), throwsStateError);
    expect(requests.last.url.path, '/v1/agents/agt_1/sessions/ses_1/end');
  });

  test('reports connecting before the session starts, then joining', () async {
    final steps = <CallProgress>[];
    var requestsAtConnecting = -1;
    await connect(
      onProgress: (step) {
        if (step == CallProgress.connecting) {
          requestsAtConnecting = requests.length;
        }
        steps.add(step);
      },
    );
    expect(requestsAtConnecting, 0);
    expect(steps, [CallProgress.connecting, CallProgress.joiningCall]);
    room.agentJoins();
    await Future<void>.delayed(Duration.zero);
    expect(steps.last, CallProgress.agentJoined);
  });

  test('a session that fails to start reports only connecting', () async {
    final steps = <CallProgress>[];
    room.prepareError = Exception('permission denied');
    await expectLater(connect(onProgress: steps.add), throwsException);
    expect(steps, [CallProgress.connecting]);
  });

  test('the extension is on client.agents.sessions', () {
    // Compiles only if the extension applies; not called (it needs LiveKit).
    final Future<AgentCall> Function(String) f =
        client().agents.sessions.connect;
    expect(f, isNotNull);
  });
}
