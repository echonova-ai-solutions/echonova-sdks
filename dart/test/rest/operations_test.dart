// Every operation in spec/mapping.json is reachable from the client, with
// every parameter, and goes to the documented method and path. Operations
// the mapping marks `excluded` are not part of this SDK yet.
import 'dart:convert';

import 'package:echonova_ai/echonova_ai.dart';
import 'package:echonova_ai/src/operations.dart';
import 'package:http/http.dart' as http;
import 'package:test/test.dart';

import '../support/rest.dart';
import '../support/spec.dart';

/// Path parameter values used for every call.
const pathValues = {
  'jobId': 'job-1',
  'publicId': 'wdg_1',
  'agentId': 'agent-1',
  'sessionId': 'session-1',
  'testRunId': 'run-1',
  'toolId': 'tool-1',
  'name': 'customer_name',
  'key': 'returning',
};

/// The `Idempotency-Key` passed to the operations that accept one.
const key = RequestOptions(idempotencyKey: 'key-1');

const terminology = Terminology([
  Keyword('KYC'),
  Keyword('Emirates NBD', variants: ['امريتس ان بي دي']),
]);

/// One call per SDK method, passing every parameter the API documents.
final calls = <String, Future<Object?> Function(EchoNova client)>{
  'textToSpeech.jobs.create': (c) => c.textToSpeech.jobs.create(
        'مرحبا',
        voiceId: 'voice-1',
        speed: 1.1,
        cfg: 2.5,
        numSteps: 64,
        tashkeel: true,
        normalize: false,
        expressiveness: 2,
        options: key,
      ),
  'textToSpeech.generate': (c) => c.textToSpeech.generate(
        'مرحبا',
        voiceId: 'voice-1',
        speed: 1.1,
        cfg: 2.5,
        numSteps: 64,
        tashkeel: true,
        normalize: false,
        expressiveness: 2,
        options: key,
      ),
  'textToSpeech.voices.list': (c) => c.textToSpeech.voices.list(),
  'textToSpeech.jobs.list': (c) =>
      c.textToSpeech.jobs.list(offset: 5, limit: 10),
  'textToSpeech.jobs.get': (c) => c.textToSpeech.jobs.get('job-1'),
  'textToSpeech.jobs.delete': (c) => c.textToSpeech.jobs.delete('job-1'),
  'speechToText.jobs.create': (c) => c.speechToText.jobs.create(
        AudioFile.fromBytes(mp3, 'call.mp3'),
        language: 'ar',
        numbersAsDigits: false,
        identifySpeakers: true,
        terminology: terminology,
        options: key,
      ),
  'speechToText.transcribe': (c) => c.speechToText.transcribe(
        AudioFile.fromBytes(mp3, 'call.mp3'),
        language: 'ar',
        numbersAsDigits: false,
        identifySpeakers: true,
        terminology: terminology,
        options: key,
      ),
  'speechToText.jobs.list': (c) =>
      c.speechToText.jobs.list(offset: 5, limit: 10),
  'speechToText.jobs.get': (c) => c.speechToText.jobs.get('job-1'),
  'speechToText.jobs.delete': (c) => c.speechToText.jobs.delete('job-1'),
  'speechToText.jobs.export': (c) =>
      c.speechToText.jobs.export('job-1', format: ExportFormat.srt, lang: 'ar'),
  'soundCleaning.clean': (c) => c.soundCleaning.clean(
        AudioFile.fromBytes(wav, 'noisy.wav'),
        cutoffFreq: 90,
        qFactor: 0.707,
        targetLufs: -16,
        truePeakDbfs: -1,
        compThreshDb: -3.8,
        compRatio: 4,
        compAttackMs: 5,
        compReleaseMs: 50,
        sampleRate: 48000,
        bitDepth: 24,
        options: key,
      ),
  'soundCleaning.jobs.list': (c) =>
      c.soundCleaning.jobs.list(offset: 5, limit: 10),
  'soundCleaning.jobs.get': (c) => c.soundCleaning.jobs.get('job-1'),
  'soundCleaning.jobs.delete': (c) => c.soundCleaning.jobs.delete('job-1'),
  'widgets.createTicket': (c) => c.widgets.createTicket(
        'wdg_1',
        user: const WidgetUser(id: 'user_8431', name: 'Sara'),
        channel: AgentChannel.chat,
        ttlSeconds: 300,
        variables: {'name': 'Sara'},
        firstMessage: const FirstMessage.none(),
      ),
  'agents.sessions.start': (c) => c.agents.sessions.start(
        'agent-1',
        channel: AgentChannel.voice,
        language: 'ar',
        variables: {'name': 'Sara', 'visits': 3, 'vip': false},
        firstMessage: const FirstMessage.preset('resume'),
        idleTimeoutSeconds: 120,
        maxPauseSeconds: 0,
        clientTools: const [
          ClientToolSpec('open_cart', description: 'Opens the cart'),
        ],
        callType: AgentCallType.avatar,
        draftWorkflow: false,
        options: key,
      ),
  'agents.sessions.list': (c) => c.agents.sessions.list('agent-1'),
  'agents.sessions.get': (c) => c.agents.sessions.get('agent-1', 'session-1'),
  'agents.sessions.end': (c) => c.agents.sessions.end('agent-1', 'session-1'),
  'agents.list': (c) =>
      c.agents.list(offset: 5, limit: 10, status: 'active', q: 'sales'),
  'agents.create': (c) => c.agents.create(
        const CreateAgentParams(
          name: 'Sales assistant',
          description: 'Answers questions about plans and prices.',
          systemPrompt: 'You are a friendly sales assistant.',
          firstMessage: 'Hello {{ name }}',
          variables: [
            {'name': 'name', 'kind': 'input', 'type': 'string'},
          ],
          voices: [
            {'voiceId': 'v1', 'language': 'ar'},
          ],
          llmModel: 'model-1',
        ),
        options: key,
      ),
  'agents.compare': (c) => c.agents.compare(['agent-1', 'agent-2']),
  'agents.get': (c) => c.agents.get('agent-1'),
  'agents.update': (c) => c.agents.update(
        'agent-1',
        const UpdateAgentParams(
          name: 'Support',
          description: '',
          systemPrompt: 'Help {{ name }}.',
          firstMessage: 'Hi',
          greetingMode: 'generated',
          variables: [],
          voices: [
            {'voiceId': 'v1', 'language': 'ar', 'isDefault': true},
          ],
          llmModel: 'model-1',
          llmTemperature: 0.4,
          llmReasoningEffort: 'low',
          settings: {
            'recordCalls': true,
            'limits': {'concurrencyLimit': null},
          },
          rag: {'enabled': true, 'topK': 4},
          dbTools: {'enabled': false, 'resourceIds': <String>[]},
          soundTags: true,
          fillers: {'enabled': true},
          interruption: {'mode': 'fast'},
          opening: {'firstSpeaker': 'caller'},
          variablesOnMissing: 'reject',
          callsOffered: 'both',
          avatar: {'provider': 'anam', 'avatarId': 'face-1'},
        ),
      ),
  'agents.duplicate': (c) =>
      c.agents.duplicate('agent-1', name: 'Support (Arabic)', options: key),
  'agents.archive': (c) => c.agents.archive('agent-1'),
  'agents.restore': (c) => c.agents.restore('agent-1'),
  'agents.conversations.list': (c) =>
      c.agents.conversations.list('agent-1', offset: 5, limit: 10),
  'agents.conversations.get': (c) =>
      c.agents.conversations.get('agent-1', 'session-1'),
  'agents.conversations.transcript': (c) => c.agents.conversations.transcript(
      'agent-1', 'session-1',
      limit: 20, before: '2026-11-02T10:00:00.000Z'),
  'agents.conversations.recording': (c) =>
      c.agents.conversations.recording('agent-1', 'session-1'),
  'agents.testRuns.list': (c) => c.agents.testRuns.list('agent-1', limit: 2),
  'agents.testRuns.get': (c) => c.agents.testRuns.get('agent-1', 'run-1'),
  'agents.knowledge.list': (c) => c.agents.knowledge.list('agent-1'),
  'agents.knowledge.addText': (c) => c.agents.knowledge.addText('agent-1',
      name: 'Prices', content: 'Plan A costs 10 credits a minute.'),
  'agents.knowledge.addWeb': (c) => c.agents.knowledge.addWeb(
        'agent-1',
        url: 'https://example.com/docs',
        name: 'Docs',
        type: 'website',
        depth: 2,
        maxUrls: 10,
      ),
  'agents.knowledge.setRag': (c) => c.agents.knowledge
      .setRag('agent-1', enabled: false, topK: 4, minSimilarity: 0.35),
  'agents.tools.list': (c) => c.agents.tools.list('agent-1'),
  'agents.tools.attach': (c) =>
      c.agents.tools.attach('agent-1', ['tool-1', 'tool-2']),
  'agents.tools.detach': (c) => c.agents.tools.detach('agent-1', ['tool-1']),
  'agents.tools.setAssignments': (c) =>
      c.agents.tools.setAssignments('agent-1', 'tool-1', [
        {'path': 'order.status', 'variable': 'order_status'},
      ]),
  'agents.workflow.get': (c) => c.agents.workflow.get('agent-1'),
  'agents.workflow.saveDraft': (c) => c.agents.workflow.saveDraft(
        'agent-1',
        {
          'workflow': {
            'nodes': <String, Object?>{},
            'edges': <String, Object?>{},
          },
          'dynamic_variables': {'customer_name': 'أحمد'},
        },
        revision: 4,
      ),
  'agents.workflow.publish': (c) =>
      c.agents.workflow.publish('agent-1', revision: 4),
  'agents.workflow.discard': (c) => c.agents.workflow.discard('agent-1'),
  'agents.workflow.remove': (c) => c.agents.workflow.remove('agent-1'),
  'agents.clientTools.list': (c) => c.agents.clientTools.list('agent-1'),
  'agents.clientTools.create': (c) => c.agents.clientTools.create(
        'agent-1',
        name: 'open_cart',
        description: 'Opens the cart screen in the app',
        parameters: [
          {'name': 'cart_id', 'type': 'string', 'required': true},
        ],
        expectsResponse: true,
        timeoutSeconds: 10,
        assignments: [
          {'path': 'cart.total', 'variable': 'cart_total'},
        ],
      ),
  'agents.clientTools.update': (c) => c.agents.clientTools.update(
        'agent-1',
        'customer_name',
        newName: 'show_cart',
        description: 'Shows the cart',
        parameters: [],
        expectsResponse: false,
        timeoutSeconds: 20,
        assignments: [],
      ),
  'agents.clientTools.remove': (c) =>
      c.agents.clientTools.remove('agent-1', 'customer_name'),
  'agents.greetingPresets.list': (c) =>
      c.agents.greetingPresets.list('agent-1'),
  'agents.greetingPresets.put': (c) => c.agents.greetingPresets.put(
        'agent-1',
        'returning',
        texts: {'ar': 'أهلا {{ customer_name }}'},
        isDefault: true,
      ),
  'agents.greetingPresets.remove': (c) =>
      c.agents.greetingPresets.remove('agent-1', 'returning'),
  'agents.variables.usage': (c) => c.agents.variables.usage('agent-1'),
  'agents.variables.rename': (c) =>
      c.agents.variables.rename('agent-1', 'customer_name', to: 'caller_name'),
  'tools.list': (c) => c.tools.list(offset: 5, limit: 10),
  'tools.get': (c) => c.tools.get('tool-1'),
  'tools.createWebhook': (c) => c.tools.createWebhook(
        name: 'Order lookup',
        description: 'Finds an order by its number.',
        webhook: {
          'target': {
            'url': 'https://api.example.com/orders/{orderId}',
            'method': 'GET',
          },
          'parameters': [
            {
              'location': 'path',
              'name': 'orderId',
              'dataType': 'string',
              'required': true,
              'valueType': 'llm',
            },
          ],
        },
        options: key,
      ),
  'tools.createOpenApi': (c) => c.tools.createOpenApi(
        name: 'Orders',
        baseUrlOverride: 'https://api.example.com',
        spec: {'openapi': '3.0.3', 'paths': <String, Object?>{}},
        url: 'https://api.example.com/openapi.json',
        description: 'Orders and refunds',
        includeOperations: ['get_order'],
        authConnectionId: 'YOUR_AUTH_CONNECTION_ID',
        operationEdits: [
          {'name': 'get_order', 'description': 'Find an order.'},
        ],
        options: key,
      ),
  'tools.previewOpenApi': (c) => c.tools.previewOpenApi(
        spec: {'openapi': '3.0.3'},
        url: 'https://api.example.com/openapi.json',
        baseUrlOverride: 'https://api.example.com',
      ),
  'secrets.list': (c) => c.secrets.list(offset: 5, limit: 10),
  'authConnections.list': (c) => c.authConnections.list(offset: 5, limit: 10),
  'agents.widget.get': (c) => c.agents.widget.get('agent-1'),
  // Any dialect the API knows: the SDK keeps no list of them.
  'agentVoices.list': (c) => c.agentVoices.list(
      offset: 5, limit: 10, dialect: 'emirati', gender: 'female', q: 'huda'),
  'llm.models': (c) => c.llm.models(),
  'llm.estimate': (c) => c.llm.estimate(model: 'gpt-4o'),
};

http.Response responseFor(String path, String method) {
  if (path.endsWith('/export')) {
    return http.Response.bytes(
      utf8.encode('1\n00:00:00,380 --> 00:00:04,120\n[Speaker 1] مرحبا\n'),
      200,
      headers: {
        'content-type': 'application/x-subrip',
        'x-request-id': 'req-export',
        'x-ratelimit-remaining': '9',
      },
    );
  }
  return ok(
    exampleData(path, method.toLowerCase()),
    headers: {'x-ratelimit-remaining': '9'},
  );
}

void main() {
  final mapping = loadSpecMap('mapping.json');
  final all = (mapping['operations']! as Map).cast<String, Object?>();
  final operations = <String, Object?>{
    for (final MapEntry(:key, :value) in all.entries)
      if (!(value! as Map).containsKey('excluded')) key: value,
  };

  final unpublished =
      maps((mapping['not_published_yet']! as Map).values.toList());

  test('the SDK operation table matches mapping.json', () {
    final fromSpec = {
      for (final op in operations.values)
        ((op! as Map)['sdk']! as Map)['dart']: (
          (op as Map)['method'],
          op['path'],
          op['idempotency_key'] ?? false,
        ),
    };
    for (final op in unpublished) {
      fromSpec[(op['sdk']! as Map)['dart']] = (op['method'], op['path'], false);
    }
    final fromSdk = {
      for (final op in allOperations)
        op.name: (op.method, op.path, op.acceptsIdempotencyKey),
    };
    expect(fromSdk, fromSpec);
    expect(allOperations, hasLength(operations.length + unpublished.length));
    expect(allOperations.where((op) => op.acceptsIdempotencyKey), [
      ttsJobsCreate,
      ttsGenerate,
      sttJobsCreate,
      sttTranscribe,
      cleanClean,
      agentSessionsStart,
      agentsCreate,
      agentsDuplicate,
      toolsCreateWebhook,
      toolsCreateOpenApi,
    ]);
  });

  test('excluded operations say why, and the SDK has none of them', () {
    final excluded = [
      for (final op in all.values.cast<Map<Object?, Object?>>())
        if (op['excluded'] case final String reason) (op, reason),
    ];
    // Every operation is either in the SDK or excluded with a reason.
    final published = allOperations.length - unpublished.length;
    expect(excluded, hasLength(all.length - published));
    for (final (op, reason) in excluded) {
      expect(reason, isNotEmpty);
      expect(
        allOperations.where(
            (sdk) => sdk.method == op['method'] && sdk.path == op['path']),
        isEmpty,
      );
    }
  });

  test('every mapped operation has a call in this test', () {
    final names = {
      for (final op in operations.values) ((op! as Map)['sdk']! as Map)['dart'],
    };
    expect(calls.keys.toSet(), names);
  });

  for (final MapEntry(key: operationId, value: raw) in operations.entries) {
    final op = (raw! as Map).cast<String, Object?>();
    final name = (op['sdk']! as Map)['dart']! as String;
    final method = op['method']! as String;
    final path = op['path']! as String;
    final params = maps(op['params']);

    test('$name ($operationId) sends every parameter', () async {
      final h = makeClient((request, _) => responseFor(path, method));
      final result = await calls[name]!(h.client);
      expect(result, isNotNull);
      expect(h.api.requests, hasLength(1));
      final request = h.api.last;

      var expectedPath = path;
      for (final MapEntry(:key, :value) in pathValues.entries) {
        expectedPath = expectedPath.replaceAll('{$key}', value);
      }
      expect(request.method, method);
      expect(request.url.path, expectedPath);
      expect(request.url.host, 'api.echonova.ai');
      expect(request.headers['authorization'], 'Bearer $testKey');

      final json = params.any((p) => p['in'] == 'json') ||
              (method == 'POST' &&
                  request.headers['content-type'] == 'application/json')
          ? (jsonDecode(request.body) as Map).cast<String, Object?>()
          : const <String, Object?>{};
      final form = params.any((p) => p['in'] == 'form')
          ? multipartParts(request)
          : const <String, Part>{};
      for (final param in params) {
        final api = param['api']! as String;
        switch (param['in']) {
          case 'path':
            expect(request.url.path, contains(pathValues[api]),
                reason: '$api in the path');
          case 'query':
            expect(request.url.queryParameters, contains(api),
                reason: '$api in the query');
          case 'json':
            expect(json, contains(api), reason: '$api in the JSON body');
          case 'form':
            expect(form, contains(api), reason: '$api in the form');
          case 'header':
            expect(request.headers, contains(api), reason: '$api header');
          default:
            fail('unknown location ${param['in']}');
        }
      }
      // The operation's rate-limit bucket is its SDK name.
      expect(h.client.rateLimits.keys, contains(name));
    });
  }
}
