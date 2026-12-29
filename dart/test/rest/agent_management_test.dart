// Agent management: agent IDs or objects, path escaping, the lost-reply
// rule for PATCH, which operations send an Idempotency-Key, and the
// behaviour the request tables can't show.
import 'dart:convert';

import 'package:echonova_ai/echonova_ai.dart';
import 'package:echonova_ai/src/operations.dart';
import 'package:http/http.dart' as http;
import 'package:test/test.dart';

import '../support/rest.dart';

const agentId = 'agt_0000000000000000000000a1';
const inProgress = 'A request with this Idempotency-Key is still running.';

Never lostResponse() => throw http.ClientException('Connection reset by peer');

const arrayRoutes = ['/sessions', '/transcript', '/test-runs', '/knowledge'];

/// Routes that answer with the whole list, after every change too.
const listRoutes = ['/client-tools', '/greeting-presets', '/variable-usage'];

http.Response anyResponse(http.Request request, int _) {
  if (request.method == 'GET' && arrayRoutes.any(request.url.path.endsWith)) {
    return ok(<Object>[]);
  }
  if (listRoutes.any(request.url.path.contains)) return ok(<Object>[]);
  return ok({
    'id': 'agt_1',
    'items': <Object>[],
    'total': 0,
    'agents': <Object>[],
    'overview': <String, Object>{},
    'token': 't',
    'status': 'active',
    'url': 'u',
  });
}

const createParams = CreateAgentParams(
  name: 'Sales',
  systemPrompt: 'Be brief.',
  voices: [
    {'voiceId': 'v1', 'language': 'ar'},
  ],
  llmModel: 'm1',
);

/// Every management method that takes an agent. Each later slice adds its
/// methods to this list.
final agentMethods = <String, Future<Object?> Function(EchoNova, Object)>{
  'agents.get': (c, a) => c.agents.get(a),
  'agents.update': (c, a) =>
      c.agents.update(a, const UpdateAgentParams(name: 'Sales')),
  'agents.duplicate': (c, a) => c.agents
      .duplicate(a, options: const RequestOptions(idempotencyKey: 'dup-1')),
  'agents.archive': (c, a) => c.agents.archive(a),
  'agents.restore': (c, a) => c.agents.restore(a),
  'agents.compare': (c, a) => c.agents.compare([a, 'agt_2']),
  'agents.sessions.start': (c, a) => c.agents.sessions
      .start(a, options: const RequestOptions(idempotencyKey: 'start-1')),
  'agents.sessions.list': (c, a) => c.agents.sessions.list(a),
  'agents.sessions.get': (c, a) => c.agents.sessions.get(a, 'ses_1'),
  'agents.sessions.end': (c, a) => c.agents.sessions.end(a, 'ses_1'),
  'agents.conversations.list': (c, a) => c.agents.conversations.list(a),
  'agents.conversations.get': (c, a) => c.agents.conversations.get(a, 'ses_1'),
  'agents.conversations.transcript': (c, a) =>
      c.agents.conversations.transcript(a, 'ses_1'),
  'agents.conversations.recording': (c, a) =>
      c.agents.conversations.recording(a, 'ses_1'),
  'agents.testRuns.list': (c, a) => c.agents.testRuns.list(a),
  'agents.testRuns.get': (c, a) => c.agents.testRuns.get(a, 'run_1'),
  'agents.knowledge.list': (c, a) => c.agents.knowledge.list(a),
  'agents.knowledge.addText': (c, a) =>
      c.agents.knowledge.addText(a, name: 'Prices', content: 'Plan A'),
  'agents.knowledge.addWeb': (c, a) =>
      c.agents.knowledge.addWeb(a, url: 'https://example.com/docs'),
  'agents.knowledge.setRag': (c, a) =>
      c.agents.knowledge.setRag(a, enabled: true),
  'agents.tools.list': (c, a) => c.agents.tools.list(a),
  'agents.tools.attach': (c, a) => c.agents.tools.attach(a, ['tl_1']),
  'agents.tools.detach': (c, a) => c.agents.tools.detach(a, ['tl_1']),
  'agents.tools.setAssignments': (c, a) =>
      c.agents.tools.setAssignments(a, 'tl_1', []),
  'agents.workflow.get': (c, a) => c.agents.workflow.get(a),
  'agents.workflow.saveDraft': (c, a) => c.agents.workflow
      .saveDraft(a, {'workflow': <String, Object?>{}}, revision: 2),
  'agents.workflow.publish': (c, a) =>
      c.agents.workflow.publish(a, revision: 2),
  'agents.workflow.discard': (c, a) => c.agents.workflow.discard(a),
  'agents.workflow.remove': (c, a) => c.agents.workflow.remove(a),
  'agents.clientTools.list': (c, a) => c.agents.clientTools.list(a),
  'agents.clientTools.create': (c, a) => c.agents.clientTools
      .create(a, name: 'open_cart', description: 'Opens it', parameters: []),
  'agents.clientTools.update': (c, a) =>
      c.agents.clientTools.update(a, 'open_cart', description: 'x'),
  'agents.clientTools.remove': (c, a) =>
      c.agents.clientTools.remove(a, 'open_cart'),
  'agents.greetingPresets.list': (c, a) => c.agents.greetingPresets.list(a),
  'agents.greetingPresets.put': (c, a) =>
      c.agents.greetingPresets.put(a, 'vip', texts: {'en': 'Hi'}),
  'agents.greetingPresets.remove': (c, a) =>
      c.agents.greetingPresets.remove(a, 'vip'),
  'agents.variables.usage': (c, a) => c.agents.variables.usage(a),
  'agents.variables.rename': (c, a) =>
      c.agents.variables.rename(a, 'customer_name', to: 'caller_name'),
  'agents.widget.get': (c, a) => c.agents.widget.get(a),
};

const widget = {
  'publicId': 'wdg_a1B2c3D4e5F6',
  'enabled': true,
  'mode': 'private',
  'allowedOrigins': ['https://shop.example.com'],
  'look': {'theme': 'auto', 'position': 'end'},
};

const workflowText = '{"workflow":{"nodes":{"start":{"type":"start"}},'
    '"edges":{}},"dynamic_variables":{"name":"أحمد"}}';

const clientTools = [
  {
    'name': 'open_cart',
    'description': 'Opens the cart screen in the app',
    'parameters': [
      {
        'name': 'size',
        'type': 'enum',
        'required': true,
        'enumValues': ['small', 'large'],
      },
      {
        'name': 'customer_name',
        'type': 'string',
        'value': '{{ customer_name }}',
      },
    ],
    'expectsResponse': true,
    'timeoutSeconds': 10,
    'assignments': [
      {'path': 'cart.total', 'variable': 'cart_total'},
    ],
  },
];

void main() {
  group('agent objects are accepted wherever an id is', () {
    final agent = AgentSummary.fromJson({'id': 'agt_1', 'name': 'Sales'});
    for (final MapEntry(key: name, value: call) in agentMethods.entries) {
      test(name, () async {
        final byId = makeClient(anyResponse);
        final byObject = makeClient(anyResponse);
        await call(byId.client, 'agt_1');
        await call(byObject.client, agent);
        expect(byId.api.requests, hasLength(1));
        expect(byObject.api.last.method, byId.api.last.method);
        expect(byObject.api.last.url, byId.api.last.url);
        expect(byObject.api.last.body, byId.api.last.body);
      });
    }

    test('a full Agent works too', () async {
      final h = makeClient(anyResponse);
      await h.client.agents.get(Agent.fromJson({'id': agentId}));
      expect(h.api.last.url.path, '/v1/agents/$agentId');
    });

    test('anything else, or an empty id, is refused before sending', () {
      final h = makeClient(anyResponse);
      for (final bad in <Object>['', '   ', 42, Object()]) {
        expect(() => h.client.agents.get(bad), throwsA(isA<UsageException>()));
        expect(
          () => h.client.agents.update(bad, const UpdateAgentParams()),
          throwsA(isA<UsageException>().having((e) => e.message, 'message',
              'expected an agent ID or an agent object')),
        );
        expect(() => h.client.agents.sessions.end(bad, 'ses_1'),
            throwsA(isA<UsageException>()));
      }
      expect(h.api.requests, isEmpty);
    });
  });

  test('management path parameters are escaped', () async {
    final h = makeClient(anyResponse);
    await h.client.agents.get('../x');
    expect(h.api.last.url.path, '/v1/agents/..%2Fx');
    await h.client.agents
        .update(' a/b c ', const UpdateAgentParams(name: 'Sales'));
    expect(h.api.last.url.path, '/v1/agents/a%2Fb%20c');
  });

  group('agents.update after a lost reply', () {
    test('is not retried, and may have executed', () async {
      final h = makeClient((_, __) => lostResponse());
      await expectLater(
        h.client.agents.update('agt_1', const UpdateAgentParams(name: 'S')),
        throwsA(isA<APIConnectionException>()
            .having((e) => e.mayHaveExecuted, 'mayHaveExecuted', isTrue)
            .having((e) => e.message, 'message',
                contains('The change may have been applied: read it back'))
            .having((e) => e.message, 'message', isNot(contains('charged')))),
      );
      expect(h.api.requests.map((r) => (r.method, r.url.path)),
          [('PATCH', '/v1/agents/agt_1')]);
      expect(h.time.sleeps, isEmpty);
    });

    test('a POST without a key keeps its own wording', () async {
      final h = makeClient((_, __) => lostResponse());
      await expectLater(
        h.client.agents.archive('agt_1'),
        throwsA(isA<APIConnectionException>()
            .having((e) => e.mayHaveExecuted, 'mayHaveExecuted', isTrue)
            .having((e) => e.message, 'message',
                contains('It may have run and been charged'))),
      );
    });
  });

  group('the Idempotency-Key', () {
    test('only the four creates send one', () {
      const expected = {
        'agents.create',
        'agents.duplicate',
        'tools.createWebhook',
        'tools.createOpenApi',
      };
      final names = {for (final op in allOperations) op.name};
      expect(names, containsAll(expected));
      final management = allOperations.where((op) =>
          const {'agents', 'tools', 'secrets', 'authConnections'}
              .contains(op.name.split('.').first) &&
          // Sessions predate management and keep their own key.
          !op.name.startsWith('agents.sessions.'));
      expect(
        {
          for (final op in management)
            if (op.acceptsIdempotencyKey) op.name,
        },
        expected,
      );
    });

    final keyed = <String, Future<Agent> Function(EchoNova, RequestOptions?)>{
      'agents.create': (c, o) => c.agents.create(createParams, options: o),
      'agents.duplicate': (c, o) => c.agents.duplicate(agentId, options: o),
    };
    for (final MapEntry(key: name, value: call) in keyed.entries) {
      test(
          '$name sends a new key per call, takes the caller key, and waits '
          'out an in-progress 409', () async {
        final random = makeClient((_, __) => ok({'id': agentId}));
        await call(random.client, null);
        await call(random.client, null);
        final keys = [
          for (final r in random.api.requests) r.headers['idempotency-key'],
        ];
        expect(keys, everyElement(isNotNull));
        expect(keys.toSet(), hasLength(2));

        final busy = makeClient((_, index) => switch (index) {
              0 => failure(409, inProgress),
              1 => lostResponse(),
              _ => ok({'id': agentId}),
            });
        final agent =
            await call(busy.client, const RequestOptions(idempotencyKey: 'k1'));
        expect(agent.id, agentId);
        expect(
            [for (final r in busy.api.requests) r.headers['idempotency-key']],
            ['k1', 'k1', 'k1']);
        expect(busy.time.sleeps.first, const Duration(seconds: 5));
      });
    }

    final unkeyed = <String, Future<Object?> Function(EchoNova)>{
      'agents.update': (c) =>
          c.agents.update(agentId, const UpdateAgentParams(name: 'x')),
      'agents.archive': (c) => c.agents.archive(agentId),
      'agents.get': (c) => c.agents.get(agentId),
    };
    for (final MapEntry(key: name, value: call) in unkeyed.entries) {
      test('$name sends none', () async {
        final h = makeClient((_, __) => ok({'id': agentId}));
        await call(h.client);
        expect(h.api.last.headers, isNot(contains('idempotency-key')));
      });
    }
    test('update refuses an idempotencyKey', () {
      final h = makeClient((_, __) => ok({'id': agentId}));
      expect(
        () => h.client.agents.update(agentId, const UpdateAgentParams(),
            options: const RequestOptions(idempotencyKey: 'k1')),
        throwsArgumentError,
      );
    });
  });

  group('request bodies', () {
    test(
        'a null inside nested settings is sent as JSON null; fields left '
        'out are not sent', () async {
      final h = makeClient((_, __) => ok({'id': agentId}));
      await h.client.agents.update(
        agentId,
        const UpdateAgentParams(
          settings: {
            'limits': {'concurrencyLimit': null, 'dailyLimit': 100},
          },
        ),
      );
      expect(h.api.last.body,
          '{"settings":{"limits":{"concurrencyLimit":null,"dailyLimit":100}}}');
    });

    test('update with nothing set sends an empty object', () async {
      final h = makeClient((_, __) => ok({'id': agentId}));
      await h.client.agents.update(agentId, const UpdateAgentParams());
      expect(jsonDecode(h.api.last.body), isEmpty);
    });

    test('duplicate without a name sends an empty body', () async {
      final h = makeClient((_, __) => ok({'id': agentId}));
      await h.client.agents.duplicate(agentId);
      await h.client.agents.duplicate(agentId, name: 'Support (Arabic)');
      expect([
        for (final r in h.api.requests) jsonDecode(r.body)
      ], [
        isEmpty,
        {'name': 'Support (Arabic)'},
      ]);
    });
  });

  group('agents.compare', () {
    test('sends the ids comma-separated and takes agents', () async {
      final h = makeClient((_, __) => ok({'agents': <Object>[]}));
      await h.client.agents.compare([
        'agt_a',
        AgentSummary.fromJson({'id': 'agt_b'})
      ]);
      expect(h.api.last.url.queryParameters, {'ids': 'agt_a,agt_b'});
    });

    test('keeps the overview keyed by agent id', () async {
      final h = makeClient((_, __) => ok({
            'agents': [
              {'id': 'agt_a', 'name': 'Sales'},
            ],
            'overview': {
              'agt_a': {'voiceCalls': 12, 'resolvedPct': null},
            },
          }, requestId: 'req-c'));
      final comparison = await h.client.agents.compare(['agt_a', 'agt_b']);
      expect(comparison.agents!.single.name, 'Sales');
      expect(comparison.overview!['agt_a']!.voiceCalls, 12);
      expect(comparison.overview!['agt_a']!.resolvedPct, isNull);
      expect(comparison.requestId, 'req-c');
    });
  });

  group('agents.list', () {
    test('pages keep status and q', () async {
      final h = makeClient((request, _) {
        final offset = int.parse(request.url.queryParameters['offset'] ?? '0');
        return ok({
          'items': [
            for (var n = 0; n < (offset == 0 ? 2 : 1); n++)
              {'id': 'agt_${offset + n}', 'name': 'Sales'},
          ],
          'total': 3,
        });
      });
      final ids = await h.client.agents
          .listAll(limit: 2, status: 'archived', q: 'sales')
          .map((agent) => agent.id)
          .toList();
      expect(ids, ['agt_0', 'agt_1', 'agt_2']);
      expect([
        for (final r in h.api.requests) r.url.queryParameters
      ], [
        {'limit': '2', 'status': 'archived', 'q': 'sales'},
        {'offset': '2', 'limit': '2', 'status': 'archived', 'q': 'sales'},
      ]);
    });

    test('keeps unknown fields and enum values', () async {
      final h = makeClient((_, __) => ok({
            'items': [
              {'id': 'agt_1', 'status': 'paused', 'newField': 1},
            ],
            'total': 1,
          }));
      final page = await h.client.agents.list();
      expect(page.items.single.status, 'paused');
      expect(page.items.single.raw['newField'], 1);
    });

    test('an agent without an id is a protocol error', () async {
      final h = makeClient((_, __) => ok({'name': 'Sales'}));
      await expectLater(
          h.client.agents.get(agentId), throwsA(isA<ProtocolException>()));
    });
  });

  group('agents.conversations.transcript', () {
    test('passes limit and before through', () async {
      final h = makeClient((_, __) => ok([
            {'id': 'msg_8', 'text': 'Hi'},
          ]));
      final messages = await h.client.agents.conversations.transcript(
          agentId, 'ses_1',
          limit: 50, before: '2026-11-02T10:00:00.000Z');
      expect(h.api.last.url.queryParameters,
          {'limit': '50', 'before': '2026-11-02T10:00:00.000Z'});
      expect(h.api.last.url.path,
          '/v1/agents/$agentId/conversations/ses_1/transcript');
      expect(messages.single.text, 'Hi');
    });

    test('sends a DateTime, local or UTC, as its UTC ISO 8601 text', () async {
      final h = makeClient((_, __) => ok(<Object>[]));
      final utc = DateTime.utc(2026, 11, 2, 6);
      await h.client.agents.conversations
          .transcript(agentId, 'ses_1', before: utc);
      expect(h.api.last.url.queryParameters,
          {'before': '2026-11-02T06:00:00.000Z'});
      await h.client.agents.conversations
          .transcript(agentId, 'ses_1', before: utc.toLocal());
      expect(h.api.last.url.queryParameters,
          {'before': '2026-11-02T06:00:00.000Z'});
    });

    test('refuses a before that is not text or a DateTime', () {
      final h = makeClient((_, __) => ok(<Object>[]));
      expect(
        () => h.client.agents.conversations
            .transcript(agentId, 'ses_1', before: 1700000000),
        throwsA(isA<UsageException>()),
      );
      expect(h.api.requests, isEmpty);
    });

    test('sends no query when none is set', () async {
      final h = makeClient((_, __) => ok(<Object>[]));
      await h.client.agents.conversations.transcript(agentId, 'ses_1');
      expect(h.api.last.url.query, isEmpty);
    });

    test('a result that is not a list is a protocol error', () async {
      final h = makeClient((_, __) => ok({'id': 'msg_1'}));
      await expectLater(
        h.client.agents.conversations.transcript(agentId, 'ses_1'),
        throwsA(isA<ProtocolException>()),
      );
    });
  });

  group('agents.conversations.recording', () {
    test('keeps the link out of toString, but in the model', () async {
      const url = 'https://storage.example.com/r.wav?sig=do-not-print';
      final h = makeClient(
          (_, __) => ok({'url': url, 'expiresAt': '2026-11-02T10:15:00Z'}));
      final link =
          await h.client.agents.conversations.recording(agentId, 'ses_1');
      expect(link.url, url);
      expect(link.expiresAt, DateTime.utc(2026, 11, 2, 10, 15));
      expect(link.toString(), isNot(contains('do-not-print')));
      expect(agentConversationsRecording.secretResponse, isTrue);
    });

    test('never copies the link into an exception', () async {
      final h = makeClient((_, __) =>
          ok({'expiresAt': '2026-11-02T10:15:00Z', 'note': 'do-not-print'}));
      await expectLater(
        h.client.agents.conversations.recording(agentId, 'ses_1'),
        throwsA(isA<ProtocolException>()
            .having((e) => e.rawBody, 'rawBody', isNull)
            .having((e) => e.toString(), 'toString',
                isNot(contains('do-not-print')))),
      );
    });
  });

  test('session and test run ids are escaped, and an empty one is refused',
      () async {
    final h = makeClient(anyResponse);
    await h.client.agents.conversations.get(agentId, ' a/b ');
    expect(h.api.last.url.path, '/v1/agents/$agentId/conversations/a%2Fb');
    await h.client.agents.testRuns.get(agentId, '../x');
    expect(h.api.last.url.path, '/v1/agents/$agentId/test-runs/..%2Fx');
    expect(() => h.client.agents.conversations.transcript(agentId, '  '),
        throwsA(isA<UsageException>()));
    expect(() => h.client.agents.testRuns.get(agentId, ''),
        throwsA(isA<UsageException>()));
    expect(h.api.requests, hasLength(2));
  });

  test('the conversations page continues through the next pages', () async {
    final h = makeClient((request, _) {
      final offset = int.parse(request.url.queryParameters['offset'] ?? '0');
      return ok({
        'items': [
          for (var n = 0; n < (offset == 0 ? 2 : 1); n++)
            {'id': 'c_${offset + n}'},
        ],
        'total': 3,
      });
    });
    final page = await h.client.agents.conversations.list(agentId, limit: 2);
    expect(page.items.map((c) => c.id), ['c_0', 'c_1']);
    final next = await page.nextPage();
    expect(next.items.map((c) => c.id), ['c_2']);
    final all = await h.client.agents.conversations
        .listAll(agentId, limit: 2)
        .map((c) => c.id)
        .toList();
    expect(all, ['c_0', 'c_1', 'c_2']);
    expect([for (final r in h.api.requests) r.url.queryParameters].take(2), [
      {'limit': '2'},
      {'offset': '2', 'limit': '2'},
    ]);
  });

  test('test runs list is a plain list, and get parses the messages', () async {
    final h = makeClient((request, _) => request.url.path.endsWith('/test-runs')
        ? ok([
            {'id': 'run_1', 'kind': 'chat', 'status': 'passed'},
          ])
        : ok({
            'id': 'run_1',
            'kind': 'chat',
            'status': 'passed',
            'turns': 2,
            'messages': [
              {'id': 'm1', 'text': 'Hi'},
            ],
          }));
    final runs = await h.client.agents.testRuns.list(agentId, limit: 5);
    expect(runs.map((r) => r.status), ['passed']);
    expect(h.api.last.url.queryParameters, {'limit': '5'});
    final run = await h.client.agents.testRuns.get(agentId, 'run_1');
    expect(run.status, 'passed');
    expect(run.messages!.single.text, 'Hi');
  });

  // --- knowledge, tools, secrets and auth connections ----------------------

  group('secrets and auth connections', () {
    test('list models no value field: values and credentials never return',
        () async {
      final h = makeClient((_, __) => ok({
            'items': [
              {
                'id': 'sec_1',
                'name': 'Orders API key',
                'createdAt': '2026-11-01T10:00:00.000Z',
                // The fake server sends it; no field reads it, raw keeps it.
                'value': 'do-not-print',
              },
            ],
            'total': 1,
          }));
      final page = await h.client.secrets.list(limit: 1);
      expect(h.api.last.url.path, '/v1/secrets');
      final secret = page.items.single;
      expect((secret.id, secret.name), ('sec_1', 'Orders API key'));
      expect(secret.createdAt, DateTime.utc(2026, 11, 1, 10));
      expect(secret.raw['value'], 'do-not-print');
      // The models have no field for a value or a credential (models_test
      // checks each field list against the schema).
      expect(secret.toString(), 'Secret(id: sec_1, name: Orders API key)');
      final connection = AuthConnection.fromJson(
          {'id': 'ac_1', 'name': 'Orders API login', 'type': 'bearer'});
      expect(connection.toString(),
          'AuthConnection(id: ac_1, name: Orders API login, type: bearer)');
    });
  });

  group('agents.tools attach and detach', () {
    test('send only the tool ids, with no Idempotency-Key', () async {
      final h = makeClient(
          (_, __) => ok({'system': <Object>[], 'attached': <Object>[]}));
      await h.client.agents.tools.attach(agentId, ['tl_1', 'tl_2']);
      await h.client.agents.tools.detach(agentId, ['tl_3']);
      expect(h.api.requests.map((r) => (r.method, r.url.path)), [
        ('POST', '/v1/agents/$agentId/tools/attach'),
        ('POST', '/v1/agents/$agentId/tools/detach'),
      ]);
      expect([
        for (final r in h.api.requests) jsonDecode(r.body)
      ], [
        {
          'toolIds': ['tl_1', 'tl_2'],
        },
        {
          'toolIds': ['tl_3'],
        },
      ]);
      for (final r in h.api.requests) {
        expect(r.headers, isNot(contains('idempotency-key')));
      }
    });

    test('a bare string is refused: toolIds is a List<String>', () {
      final h = makeClient((_, __) => ok({}));
      final Function attach = h.client.agents.tools.attach;
      expect(() => Function.apply(attach, [agentId, 'tl_1']),
          throwsA(isA<TypeError>()));
      expect(h.api.requests, isEmpty);
    });

    test('return the agent tools', () async {
      final h = makeClient((_, __) => ok({
            'system': [
              {'key': 'web_search', 'name': 'Web search', 'enabled': true},
            ],
            'attached': [
              {
                'id': 'tl_1',
                'assignments': [
                  {'path': 'order.status', 'variable': 'order_status'},
                ],
              },
            ],
          }, requestId: 'req-t'));
      final listed = await h.client.agents.tools.attach(agentId, ['tl_1']);
      expect(listed.system!.single.enabled, isTrue);
      expect(
          listed.attached!.single.assignments!.single.variable, 'order_status');
      expect(listed.requestId, 'req-t');
    });

    test('setAssignments escapes the tool id and refuses an empty one',
        () async {
      final h = makeClient(
          (_, __) => ok({'system': <Object>[], 'attached': <Object>[]}));
      await h.client.agents.tools.setAssignments(agentId, 'a/b', [
        {'path': 'order.status', 'variable': 'order_status'},
      ]);
      expect((h.api.last.method, h.api.last.url.path),
          ('PUT', '/v1/agents/$agentId/tools/a%2Fb/assignments'));
      expect(() => h.client.agents.tools.setAssignments(agentId, ' ', []),
          throwsA(isA<UsageException>()));
      expect(h.api.requests, hasLength(1));
    });
  });

  group('workspace tools', () {
    const webhook = {
      'target': {'url': 'https://api.example.com/ping', 'method': 'POST'},
    };

    test('creates send a fresh key each call, and a given one overrides',
        () async {
      final h = makeClient((_, __) => ok({'id': 'tl_1', 'type': 'webhook'}));
      await h.client.tools.createWebhook(name: 'Ping', webhook: webhook);
      await h.client.tools.createWebhook(name: 'Ping', webhook: webhook);
      await h.client.tools.createOpenApi(
          name: 'Orders',
          url: 'https://api.example.com/o.json',
          baseUrlOverride: 'https://x.io');
      await h.client.tools.createWebhook(
          name: 'Ping',
          webhook: webhook,
          options: const RequestOptions(idempotencyKey: 'my-key-1'));
      final keys = [
        for (final r in h.api.requests) r.headers['idempotency-key'],
      ];
      expect(keys.take(3), everyElement(isNotNull));
      expect(keys.take(3).toSet(), hasLength(3));
      expect(keys[3], 'my-key-1');
    });

    final keyed = <String, Future<Tool> Function(EchoNova, RequestOptions?)>{
      'tools.createWebhook': (c, o) =>
          c.tools.createWebhook(name: 'Ping', webhook: webhook, options: o),
      'tools.createOpenApi': (c, o) => c.tools.createOpenApi(
          name: 'O',
          url: 'https://x.io/o.json',
          baseUrlOverride: 'https://x.io',
          options: o),
    };
    for (final MapEntry(key: name, value: call) in keyed.entries) {
      test('$name waits out an in-progress 409 with the same key', () async {
        final busy = makeClient((_, index) => switch (index) {
              0 => failure(409, inProgress),
              1 => lostResponse(),
              _ => ok({'id': 'tl_1'}),
            });
        final created =
            await call(busy.client, const RequestOptions(idempotencyKey: 'k1'));
        expect(created.id, 'tl_1');
        expect(
            [for (final r in busy.api.requests) r.headers['idempotency-key']],
            ['k1', 'k1', 'k1']);
      });
    }

    test('the OpenAPI spec is sent as given', () async {
      final spec = {
        'paths': {
          '/a/{item_id}': {
            'get': {'operationId': 'get_item'},
          },
        },
        'x_meta': {'owner_team': null},
      };
      final h = makeClient((_, __) => ok(
          {'apiTitle': 'A', 'operations': <Object>[], 'warnings': <Object>[]}));
      await h.client.tools.previewOpenApi(
          spec: spec, baseUrlOverride: 'https://api.example.com');
      expect(jsonDecode(h.api.last.body),
          {'spec': spec, 'baseUrlOverride': 'https://api.example.com'});
      expect(h.api.last.headers, isNot(contains('idempotency-key')));
    });

    test('get escapes the tool id and refuses an empty one', () async {
      final h = makeClient((_, __) => ok({'id': 'tl_1'}));
      await h.client.tools.get(' a/b ');
      expect(h.api.last.url.path, '/v1/tools/a%2Fb');
      expect(() => h.client.tools.get(''), throwsA(isA<UsageException>()));
      expect(() => h.client.tools.get('..'), throwsA(isA<UsageException>()));
      expect(h.api.requests, hasLength(1));
    });

    final lists = <String, (String, Stream<String> Function(EchoNova))>{
      'tools': (
        '/v1/tools',
        (c) => c.tools.listAll(limit: 2).map((t) => t.id),
      ),
      'secrets': (
        '/v1/secrets',
        (c) => c.secrets.listAll(limit: 2).map((s) => s.id),
      ),
      'authConnections': (
        '/v1/auth-connections',
        (c) => c.authConnections.listAll(limit: 2).map((a) => a.id),
      ),
    };
    for (final MapEntry(key: name, value: (path, walk)) in lists.entries) {
      test('$name.list pages through', () async {
        final h = makeClient((request, _) {
          final offset =
              int.parse(request.url.queryParameters['offset'] ?? '0');
          return ok({
            'items': [
              for (var n = 0; n < (offset == 0 ? 2 : 1); n++)
                {'id': 'id_${offset + n}', 'name': 'T'},
            ],
            'total': 3,
          });
        });
        expect(await walk(h.client).toList(), ['id_0', 'id_1', 'id_2']);
        expect([for (final r in h.api.requests) r.url.path], [path, path]);
        expect([
          for (final r in h.api.requests) r.url.queryParameters
        ], [
          {'limit': '2'},
          {'offset': '2', 'limit': '2'},
        ]);
      });
    }
  });

  // --- workflow ------------------------------------------------------------

  group('agents.workflow', () {
    test('get parses the document text, and raw keeps the text', () async {
      final h = makeClient((_, __) => ok(
          {'document': workflowText, 'revision': 4, 'needsAttention': null},
          requestId: 'req-w'));
      final workflow = await h.client.agents.workflow.get(agentId);
      expect(workflow.document, {
        'workflow': {
          'nodes': {
            'start': {'type': 'start'},
          },
          'edges': <String, Object?>{},
        },
        'dynamic_variables': {'name': 'أحمد'},
      });
      expect(workflow.raw['document'], workflowText);
      expect(workflow.revision, 4);
      expect(workflow.requestId, 'req-w');
      final discarded = await h.client.agents.workflow.discard(agentId);
      expect(discarded.document, workflow.document);

      final empty =
          makeClient((_, __) => ok({'document': null, 'revision': 0}));
      final none = await empty.client.agents.workflow.get(agentId);
      expect(none.document, isNull); // the agent has no workflow
    });

    for (final text in ['{not json', '[1, 2]', '"just text"', '42', '']) {
      test('get tolerates ${jsonEncode(text)}, which is not a JSON object',
          () async {
        final h = makeClient((_, __) => ok({'document': text, 'revision': 4}));
        final workflow = await h.client.agents.workflow.get(agentId);
        expect(workflow.document, isEmpty);
        expect(workflow.raw['document'], text);
        expect(workflow.revision, 4);
      });
    }

    test(
        'saveDraft sends the document as compact JSON text, as written, '
        'with the revision', () async {
      final h = makeClient((_, __) => ok({'document': '{}', 'revision': 1}));
      await h.client.agents.workflow.saveDraft(
          agentId,
          {
            'dynamic_variables': {'customer_name': 'أحمد', 'order_id': null},
          },
          revision: 0);
      expect((h.api.last.method, h.api.last.url.path),
          ('PUT', '/v1/agents/$agentId/workflow/draft'));
      expect(jsonDecode(h.api.last.body), {
        'document':
            '{"dynamic_variables":{"customer_name":"أحمد","order_id":null}}',
        'revision': 0,
      });
      expect(h.api.last.headers, isNot(contains('idempotency-key')));
    });

    test('saveDraft refuses a document that is not a map: it is typed', () {
      final h = makeClient((_, __) => ok({}));
      final Function saveDraft = h.client.agents.workflow.saveDraft;
      for (final document in <Object?>[
        '{"workflow":{}}',
        ['workflow'],
        null
      ]) {
        expect(
            () =>
                Function.apply(saveDraft, [agentId, document], {#revision: 1}),
            throwsA(isA<TypeError>()));
      }
      expect(h.api.requests, isEmpty);
    });

    final cyclic = <String, Object?>{'name': 'loop'};
    cyclic['self'] = cyclic;
    final notJson = <String, Object?>{
      'NaN': double.nan,
      'infinity': double.infinity,
      'negative infinity': [double.negativeInfinity],
      'a DateTime': DateTime.utc(2026, 12),
      'an object with toJson': AgentSummary.fromJson({'id': 'agt_1'}),
      'a map with int keys': {1: 'one'},
      'a cycle': cyclic,
    };
    for (final MapEntry(key: name, value: value) in notJson.entries) {
      test('saveDraft refuses $name inside the document, and sends nothing',
          () {
        final h = makeClient((_, __) => ok({}));
        expect(
          () => h.client.agents.workflow
              .saveDraft(agentId, {'dynamic_variables': value}, revision: 1),
          throwsA(isA<UsageException>().having((e) => e.message, 'message',
              startsWith('document must hold only JSON values'))),
        );
        expect(h.api.requests, isEmpty);
      });
    }

    test('saveDraft refuses a document nested too deep for JSON', () {
      var deep = <String, Object?>{};
      for (var n = 0; n < 100000; n++) {
        deep = {'a': deep};
      }
      final h = makeClient((_, __) => ok({}));
      expect(
        () => h.client.agents.workflow.saveDraft(agentId, deep, revision: 1),
        throwsA(isA<UsageException>().having((e) => e.message, 'message',
            'document must hold only JSON values: it is nested too deep')),
      );
      expect(h.api.requests, isEmpty);
    });

    final conflicts = <String, Future<Object?> Function(EchoNova)>{
      'saveDraft': (c) => c.agents.workflow
          .saveDraft(agentId, {'workflow': <String, Object?>{}}, revision: 3),
      'publish': (c) => c.agents.workflow.publish(agentId, revision: 3),
    };
    for (final MapEntry(key: name, value: call) in conflicts.entries) {
      test(
          '$name: a changed draft throws ConflictException, still an '
          'InvalidRequestException, after one request', () async {
        final h = makeClient((_, __) => failure(
            409, 'The workflow was changed elsewhere, reload and try again'));
        await expectLater(
            call(h.client),
            throwsA(isA<ConflictException>()
                .having((e) => e, 'error', isA<InvalidRequestException>())));
        expect(h.api.requests, hasLength(1));
      });
    }

    test('saveDraft is not retried after a lost reply', () async {
      final h = makeClient((_, __) => lostResponse());
      await expectLater(
        h.client.agents.workflow
            .saveDraft(agentId, {'workflow': <String, Object?>{}}, revision: 3),
        throwsA(isA<APIConnectionException>()
            .having((e) => e.mayHaveExecuted, 'mayHaveExecuted', isTrue)),
      );
      expect(h.api.requests, hasLength(1));
    });

    test('publish sends the revision; remove and discard send no body',
        () async {
      final h = makeClient((request, _) => request.url.path.endsWith('/publish')
          ? ok({
              'published': false,
              'version': null,
              'publishedAt': null,
              'findings': [
                {'level': 'error', 'code': 'unknown_tool', 'nodeId': 'lookup'},
              ],
            })
          : ok({'removed': true, 'revision': 0, 'document': null}));
      final result =
          await h.client.agents.workflow.publish(agentId, revision: 3);
      expect(jsonDecode(h.api.last.body), {'revision': 3});
      expect(result.published, isFalse);
      expect(result.findings!.single.code, 'unknown_tool');
      final removed = await h.client.agents.workflow.remove(agentId);
      expect(removed.removed, isTrue);
      await h.client.agents.workflow.discard(agentId);
      expect([
        for (final r in h.api.requests.skip(1)) (r.method, r.url.path, r.body),
      ], [
        ('DELETE', '/v1/agents/$agentId/workflow', ''),
        ('POST', '/v1/agents/$agentId/workflow/discard', ''),
      ]);
    });
  });

  // --- client tools, greeting presets, variables ---------------------------

  group('agents.clientTools', () {
    test('every change answers with the whole list', () async {
      final h = makeClient((_, __) => ok(clientTools, requestId: 'req-ct'));
      final results = [
        await h.client.agents.clientTools.list(agentId),
        await h.client.agents.clientTools.create(agentId,
            name: 'open_cart', description: 'Opens it', parameters: []),
        await h.client.agents.clientTools
            .update(agentId, 'open_cart', timeoutSeconds: 20),
        await h.client.agents.clientTools.remove(agentId, 'close_cart'),
      ];
      for (final tools in results) {
        final tool = tools.single;
        expect((tool.name, tool.expectsResponse, tool.timeoutSeconds),
            ('open_cart', true, 10.0));
        expect(tool.parameters![0].enumValues, ['small', 'large']);
        expect(tool.parameters![1].value, '{{ customer_name }}');
        expect(tool.assignments!.single.variable, 'cart_total');
        expect(tool.raw, clientTools.single);
        expect(tool.requestId, 'req-ct');
      }
      expect([for (final r in h.api.requests) r.method],
          ['GET', 'POST', 'PATCH', 'DELETE']);
      for (final r in h.api.requests) {
        expect(r.headers, isNot(contains('idempotency-key')));
      }
    });

    test('create sends the camelCase fields as given', () async {
      final h = makeClient((_, __) => ok(<Object>[]));
      await h.client.agents.clientTools.create(
        agentId,
        name: 'open_cart',
        description: 'Opens the cart screen in the app',
        parameters: [
          {
            'name': 'size',
            'type': 'enum',
            'enumValues': ['small', 'large'],
          },
          {'name': 'customer_name', 'type': 'string', 'value': '{{ x }}'},
        ],
        expectsResponse: false,
        assignments: [
          {'path': 'cart.total', 'variable': 'cart_total'},
        ],
      );
      expect(jsonDecode(h.api.last.body), {
        'name': 'open_cart',
        'description': 'Opens the cart screen in the app',
        'parameters': [
          {
            'name': 'size',
            'type': 'enum',
            'enumValues': ['small', 'large'],
          },
          {'name': 'customer_name', 'type': 'string', 'value': '{{ x }}'},
        ],
        'expectsResponse': false,
        'assignments': [
          {'path': 'cart.total', 'variable': 'cart_total'},
        ],
      });
    });

    test('update renames with newName: the path keeps the current name',
        () async {
      final h = makeClient((_, __) => ok(<Object>[]));
      await h.client.agents.clientTools
          .update(agentId, 'open_cart', newName: 'show_cart');
      await h.client.agents.clientTools.update(agentId, 'open_cart');
      expect(h.api.requests.first.url.path,
          '/v1/agents/$agentId/client-tools/open_cart');
      expect([
        for (final r in h.api.requests) jsonDecode(r.body)
      ], [
        {'name': 'show_cart'},
        <String, Object?>{},
      ]);
    });

    test('a result that is not a list is a protocol error', () async {
      final h = makeClient((_, __) => ok({'name': 'open_cart'}));
      await expectLater(h.client.agents.clientTools.list(agentId),
          throwsA(isA<ProtocolException>()));
    });
  });

  group('agents.greetingPresets', () {
    test('put sends texts untouched, with no Idempotency-Key, and parses',
        () async {
      final h = makeClient((_, __) => ok([
            {
              'key': 'vip',
              'texts': {'ar': 'أهلا {{ customer_name }}', 'en_gb': 'Hi'},
              'isDefault': true,
            },
          ]));
      final result = await h.client.agents.greetingPresets.put(agentId, 'vip',
          texts: {'ar': 'أهلا {{ customer_name }}', 'en_gb': 'Hi'});
      expect((h.api.last.method, h.api.last.url.path),
          ('PUT', '/v1/agents/$agentId/greeting-presets/vip'));
      expect(jsonDecode(h.api.last.body), {
        'texts': {'ar': 'أهلا {{ customer_name }}', 'en_gb': 'Hi'},
      });
      expect(h.api.last.headers, isNot(contains('idempotency-key')));
      expect(result.single.texts,
          {'ar': 'أهلا {{ customer_name }}', 'en_gb': 'Hi'});
      expect(result.single.isDefault, isTrue);
      await h.client.agents.greetingPresets
          .put(agentId, 'vip', texts: {'en': 'Hi'}, isDefault: false);
      expect(jsonDecode(h.api.last.body), {
        'texts': {'en': 'Hi'},
        'isDefault': false,
      });
    });

    test('put is not retried after a lost reply', () async {
      final h = makeClient((_, __) => lostResponse());
      await expectLater(
        h.client.agents.greetingPresets
            .put(agentId, 'vip', texts: {'en': 'Hi'}),
        throwsA(isA<APIConnectionException>()
            .having((e) => e.mayHaveExecuted, 'mayHaveExecuted', isTrue)),
      );
      expect(h.api.requests, hasLength(1));
    });
  });

  test('agents.variables: usage lists the places; rename returns the agent',
      () async {
    final h =
        makeClient((request, _) => request.url.path.endsWith('/variable-usage')
            ? ok([
                {
                  'name': 'customer_name',
                  'usedIn': ['systemPrompt', 'tool:create_booking'],
                },
              ])
            : ok({'id': agentId, 'name': 'Sales'}));
    final usage = await h.client.agents.variables.usage(agentId);
    expect(usage.single.name, 'customer_name');
    expect(usage.single.usedIn, ['systemPrompt', 'tool:create_booking']);
    final agent = await h.client.agents.variables
        .rename(agentId, 'customer_name', to: 'caller_name');
    expect(agent.id, agentId);
    expect((h.api.last.method, h.api.last.url.path),
        ('POST', '/v1/agents/$agentId/variables/customer_name/rename'));
    expect(jsonDecode(h.api.last.body), {'to': 'caller_name'});
  });

  group('client tool names, preset keys and variable names in the path', () {
    test('are escaped', () async {
      final h = makeClient(anyResponse);
      await h.client.agents.clientTools.remove('../x', ' a/b c ');
      await h.client.agents.greetingPresets
          .put('agt_1', 'a/b?c', texts: {'en': 'Hi'});
      await h.client.agents.variables.rename('agt_1', 'x/../y', to: 'z');
      expect([
        for (final r in h.api.requests) r.url.path
      ], [
        '/v1/agents/..%2Fx/client-tools/a%2Fb%20c',
        '/v1/agents/agt_1/greeting-presets/a%2Fb%3Fc',
        '/v1/agents/agt_1/variables/x%2F..%2Fy/rename',
      ]);
    });

    for (final value in ['', '  ', '.', '..']) {
      test('refuse ${jsonEncode(value)} before sending', () {
        final h = makeClient(anyResponse);
        final calls = <Object? Function()>[
          () => h.client.agents.clientTools
              .update(agentId, value, description: 'x'),
          () => h.client.agents.clientTools.remove(agentId, value),
          () => h.client.agents.greetingPresets
              .put(agentId, value, texts: {'en': 'Hi'}),
          () => h.client.agents.greetingPresets.remove(agentId, value),
          () => h.client.agents.variables.rename(agentId, value, to: 'z'),
        ];
        for (final call in calls) {
          expect(call, throwsA(isA<UsageException>()));
        }
        expect(h.api.requests, isEmpty);
      });
    }
  });

  // --- widget, agent voices, language models -------------------------------

  group('agents.widget.get', () {
    test('parses the settings, and gives null without a widget', () async {
      final h = makeClient((_, __) => ok(widget, requestId: 'req-w'));
      final settings = await h.client.agents.widget
          .get(AgentSummary.fromJson({'id': agentId}));
      expect(h.api.last.url.path, '/v1/agents/$agentId/widget');
      expect(settings!.publicId, 'wdg_a1B2c3D4e5F6');
      expect(settings.enabled, isTrue);
      expect(settings.mode, 'private');
      expect(settings.allowedOrigins, ['https://shop.example.com']);
      expect((settings.look!.theme, settings.look!.position), ('auto', 'end'));
      expect(settings.requestId, 'req-w');
      expect(settings.raw, widget);

      final none = makeClient((_, __) => ok(null));
      final AgentWidgetSettings? missing =
          await none.client.agents.widget.get(agentId);
      expect(missing, isNull);
      final raw = await none.client.agents.widget.getWithResponse(agentId);
      expect(raw.parse(), isNull);
    });

    test('a widget that is not an object is a protocol error', () async {
      final h = makeClient((_, __) => ok('wdg_1'));
      await expectLater(h.client.agents.widget.get(agentId),
          throwsA(isA<ProtocolException>()));
    });
  });

  group('agentVoices.list', () {
    const voice = {
      'id': 'v1',
      'name': 'huda',
      'displayName': {'en': 'Huda', 'ar': 'هدى'},
      'dialect': 'emirati',
      'gender': 'female',
      'language': 'ar',
      'type': 'public',
    };

    test('pages keep the filters and the voice fields', () async {
      final h = makeClient((request, _) => ok({
            'items': [
              if (request.url.queryParameters['offset'] == '1')
                {...voice, 'id': 'v2'}
              else
                voice,
            ],
            'total': 2,
          }));
      final page = await h.client.agentVoices
          .list(limit: 1, dialect: 'emirati', gender: 'female', q: 'hu');
      final first = page.items.single;
      expect(first.displayName!.ar, 'هدى');
      expect((first.dialect, first.gender, first.type),
          ('emirati', 'female', 'public'));
      final all = await h.client.agentVoices
          .listAll(limit: 1, dialect: 'emirati', gender: 'female', q: 'hu')
          .map((v) => v.id)
          .toList();
      expect(all, ['v1', 'v2']);
      expect([
        for (final r in h.api.requests) r.url.queryParameters
      ], [
        {'limit': '1', 'dialect': 'emirati', 'gender': 'female', 'q': 'hu'},
        {'limit': '1', 'dialect': 'emirati', 'gender': 'female', 'q': 'hu'},
        {
          'offset': '1',
          'limit': '1',
          'dialect': 'emirati',
          'gender': 'female',
          'q': 'hu',
        },
      ]);
      expect(h.api.requests.first.url.path, '/v1/agent-voices');
    });

    test('sends no query when none is set', () async {
      final h = makeClient((_, __) => ok({'items': <Object>[], 'total': 0}));
      await h.client.agentVoices.list();
      expect(h.api.last.url.query, isEmpty);
    });

    test('a voice without an id is a protocol error', () async {
      final h = makeClient((_, __) => ok({
            'items': [
              {'name': 'huda'},
            ],
            'total': 1,
          }));
      await expectLater(
          h.client.agentVoices.list(), throwsA(isA<ProtocolException>()));
    });
  });

  group('llm', () {
    test('models is a plain list; deprecatesAt is the number the API sent',
        () async {
      final h = makeClient((_, __) => ok([
            {
              'provider': 'openai',
              'model': 'gpt-4o',
              'label': 'GPT-4o',
              'deprecatesAt': null,
            },
            {
              'provider': 'openai',
              'model': 'old-model',
              'label': 'Old',
              'deprecatesAt': 1798761600000.5,
            },
          ], requestId: 'req-m'));
      final models = await h.client.llm.models();
      expect(h.api.last.url.path, '/v1/llm/models');
      expect([for (final m in models) (m.label, m.deprecatesAt)],
          [('GPT-4o', null), ('Old', 1798761600000.5)]);
      expect(models.first.requestId, 'req-m');
    });

    test('estimate sends the model, and keeps unpriced models as null',
        () async {
      final h = makeClient((_, __) => ok({
            'model': 'gpt-4o',
            'creditsPerMinute': null,
            'creditsPerMillionOnYourPlan': null,
            'creditsPerMillionAtCurrentRate': {
              'input': 10,
              'output': 40,
              'cachedInput': null,
              'cacheWrite': 2.5,
            },
          }));
      final estimate = await h.client.llm.estimate(model: 'gpt-4o');
      expect(h.api.last.url.queryParameters, {'model': 'gpt-4o'});
      expect(estimate.creditsPerMinute, isNull);
      expect(estimate.creditsPerMillionOnYourPlan, isNull);
      final rate = estimate.creditsPerMillionAtCurrentRate!;
      expect((rate.input, rate.output, rate.cachedInput, rate.cacheWrite),
          (10.0, 40.0, null, 2.5));
    });
  });
}
