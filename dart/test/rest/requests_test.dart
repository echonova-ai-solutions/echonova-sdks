// Request shapes: method, path, query, JSON bodies and multipart parts with
// their content types.
import 'dart:convert';

import 'package:echonova_ai/echonova_ai.dart';
import 'package:http/http.dart' as http;
import 'package:test/test.dart';

import '../support/rest.dart';

Map<String, Object?> jsonBody(String body) =>
    (jsonDecode(body) as Map).cast<String, Object?>();

void main() {
  test('generate sends only the options that were set', () async {
    final h = makeClient((_, __) => ok({
          'jobId': jobId,
          'status': 'completed',
          'audioUrl': signedUrl,
          'creditsConsumed': 41,
        }));
    final result =
        await h.client.textToSpeech.generate('  مرحبا  ', voiceId: 'v1');
    final request = h.api.last;
    expect(request.method, 'POST');
    expect(request.url.toString(),
        'https://api.echonova.ai/v1/text-to-speech/sync');
    expect(request.headers['content-type'], 'application/json');
    expect(request.headers['accept'], 'application/json');
    expect(request.headers['user-agent'], startsWith('echonova-dart/'));
    expect(jsonBody(request.body), {'text': '  مرحبا  ', 'voiceId': 'v1'});
    expect(utf8.decode(request.bodyBytes), contains('مرحبا'));
    expect(result.jobId, jobId);
    expect(result.creditsConsumed, 41);
    expect(result.requestId, 'req-1');

    await h.client.textToSpeech.jobs.create('hi',
        voiceId: 'v1',
        speed: 1.5,
        numSteps: 16,
        normalize: false,
        expressiveness: 0);
    expect(h.api.last.url.path, '/v1/text-to-speech');
    expect(jsonBody(h.api.last.body), {
      'text': 'hi',
      'voiceId': 'v1',
      'speed': 1.5,
      'numSteps': 16,
      'normalize': false,
      'expressiveness': 0,
    });

    await h.client.textToSpeech
        .generate('hi', voiceId: 'v1', expressiveness: 3);
    expect(jsonBody(h.api.last.body),
        {'text': 'hi', 'voiceId': 'v1', 'expressiveness': 3});
  });

  test(
      'Speech to Text uploads: snake_case fields, terminology as a JSON '
      'string, and the audio type', () async {
    final h =
        makeClient((_, __) => ok({'jobId': jobId, 'status': 'processing'}));
    await h.client.speechToText.jobs.create(
      AudioFile.fromBytes(mp3, 'call.mp3'),
      language: 'ar',
      numbersAsDigits: false,
      identifySpeakers: true,
      terminology: const Terminology([
        Keyword('KYC'),
        Keyword('Emirates NBD',
            variants: ['امريتس ان بي دي'],
            contextWords: ['bank'],
            needsContext: true),
      ]),
    );
    final request = h.api.last;
    expect(request.method, 'POST');
    expect(request.url.path, '/v1/speech-to-text');
    final parts = multipartParts(request);
    expect(parts.keys.toList(), [
      'language',
      'numbers_as_digits',
      'identify_speakers',
      'terminology',
      'file',
    ]);
    final fields = formFields(request);
    expect(fields['language'], 'ar');
    expect(fields['numbers_as_digits'], 'false');
    expect(fields['identify_speakers'], 'true');
    expect(jsonDecode(fields['terminology']!), {
      'keywords': [
        'KYC',
        {
          'term': 'Emirates NBD',
          'variants': ['امريتس ان بي دي'],
          'context_words': ['bank'],
          'needs_context': true,
        },
      ],
    });
    final file = parts['file']!;
    expect(file.filename, 'call.mp3');
    expect(file.contentType, 'audio/mpeg');
    expect(file.value, mp3);
  });

  test('only the language is sent when no option is set', () async {
    final h = makeClient((_, __) =>
        ok({'jobId': jobId, 'status': 'completed', 'transcription': 'hi'}));
    final result = await h.client.speechToText
        .transcribe(AudioFile.fromBytes(wav, 'a.wav'), language: 'en');
    expect(h.api.last.url.path, '/v1/speech-to-text/sync');
    expect(formFields(h.api.last), {'language': 'en'});
    expect(multipartParts(h.api.last)['file']!.contentType, 'audio/wav');
    expect(result.transcription, 'hi');
  });

  test('without a language none is sent, and the API uses auto', () async {
    final h = makeClient((_, __) => ok({
          'jobId': jobId,
          'status': 'completed',
          'transcription': 'hi',
          'language': 'auto',
        }));
    final result = await h.client.speechToText
        .transcribe(AudioFile.fromBytes(wav, 'a.wav'));
    expect(multipartParts(h.api.last).keys, ['file']);
    expect(result.language, 'auto');

    await h.client.speechToText.jobs.create(AudioFile.fromBytes(wav, 'a.wav'));
    expect(h.api.last.url.path, '/v1/speech-to-text');
    expect(multipartParts(h.api.last).keys, ['file']);

    await h.client.speechToText
        .transcribe(AudioFile.fromBytes(wav, 'a.wav'), language: 'auto');
    expect(formFields(h.api.last), {'language': 'auto'});
    await h.client.speechToText.jobs.create(AudioFile.fromBytes(wav, 'a.wav'),
        language: 'auto', numbersAsDigits: true);
    expect(formFields(h.api.last),
        {'language': 'auto', 'numbers_as_digits': 'true'});
  });

  test('a raw terminology JSON is sent as given', () async {
    final h =
        makeClient((_, __) => ok({'jobId': jobId, 'status': 'processing'}));
    await h.client.speechToText.jobs.create(
      AudioFile.fromBytes(wav, 'a.wav'),
      language: 'ar',
      terminology: const Terminology.fromJson({
        'keywords': [
          {'term': 'X', 'future_option': 1},
        ],
      }),
    );
    expect(jsonDecode(formFields(h.api.last)['terminology']!), {
      'keywords': [
        {'term': 'X', 'future_option': 1},
      ],
    });
  });

  test('Sound Cleaning fields are camelCase and only the ones set', () async {
    final h = makeClient((_, __) => ok({
          'id': jobId,
          'status': 'completed',
          'fileName': 'noisy.wav',
          'outputUrl': signedUrl,
          'creditsConsumed': 207,
          'metrics': {'sampleRate': 48000, 'bitDepth': 24},
        }));
    final job = await h.client.soundCleaning.clean(
      AudioFile.fromBytes(wav, 'noisy.wav'),
      targetLufs: -16,
      qFactor: 0.707,
      sampleRate: 48000,
      bitDepth: 24,
    );
    expect(h.api.last.url.path, '/v1/sound-cleaning');
    expect(formFields(h.api.last), {
      'qFactor': '0.707',
      'targetLufs': '-16',
      'sampleRate': '48000',
      'bitDepth': '24',
    });
    final file = multipartParts(h.api.last)['file']!;
    expect(file.contentType, 'audio/wav');
    expect(file.filename, 'noisy.wav');
    expect(job.metrics!.sampleRate, 48000);
    expect(job.creditsConsumed, 207);
  });

  test('job IDs are percent-encoded into the path', () async {
    final h = makeClient((_, __) => ok({'id': 'a/b', 'status': 'completed'}));
    await h.client.textToSpeech.jobs.get(' a/b ');
    expect(h.api.last.url.toString(),
        'https://api.echonova.ai/v1/text-to-speech/jobs/a%2Fb');
    expect(() => h.client.textToSpeech.jobs.get('  '),
        throwsA(isA<UsageException>()));
    expect(h.api.requests, hasLength(1));
  });

  test('a job ID of "." or ".." is refused before any request', () async {
    final h = makeClient((_, __) => ok({'id': 'x', 'status': 'completed'}));
    for (final id in ['.', '..', ' .. ']) {
      expect(() => h.client.textToSpeech.jobs.get(id),
          throwsA(isA<UsageException>()));
      expect(() => h.client.speechToText.jobs.delete(id),
          throwsA(isA<UsageException>()));
    }
    expect(h.api.requests, isEmpty);
    // Dots inside an ID are fine.
    await h.client.textToSpeech.jobs.get('a..b');
    expect(h.api.last.url.path, '/v1/text-to-speech/jobs/a..b');
  });

  test('list sends offset and limit only when set', () async {
    final h = makeClient((_, __) => ok({'items': <Object>[], 'total': 0}));
    await h.client.speechToText.jobs.list();
    expect(h.api.last.url.query, isEmpty);
    await h.client.speechToText.jobs.list(offset: 40, limit: 20);
    expect(h.api.last.url.queryParameters, {'offset': '40', 'limit': '20'});
    expect(
        () => h.client.speechToText.jobs.list(limit: 0), throwsArgumentError);
  });

  test('export returns the file as text, exportJson parses it', () async {
    final h = makeClient((request, _) {
      final format = request.url.queryParameters['format'];
      return format == 'json'
          ? textResponse(jsonEncode({
              'id': jobId,
              'text': 'مرحبا',
              'speakers': [
                {'id': 'spk0', 'label': 'المتحدث 1', 'talkTime': 1.5},
              ],
              'segments': <Object>[],
            }))
          : textResponse('مرحبا بكم');
    });
    final text = await h.client.speechToText.jobs
        .export(jobId, format: ExportFormat.txt);
    expect(text, 'مرحبا بكم');
    expect(h.api.last.url.path, '/v1/speech-to-text/jobs/$jobId/export');
    expect(h.api.last.url.queryParameters, {'format': 'txt'});
    expect(h.api.last.headers['accept'], '*/*');

    final export =
        await h.client.speechToText.jobs.exportJson(jobId, lang: 'ar');
    expect(h.api.last.url.queryParameters, {'format': 'json', 'lang': 'ar'});
    expect(export.speakers!.single.label, 'المتحدث 1');
    expect(export.requestId, 'req-export');
  });

  test('stream tokens are asked for with no body', () async {
    final h = makeClient((_, __) => ok({
          'token': 'est_example',
          'expiresAt': '2026-12-27T09:31:00.000Z',
          'expiresIn': 60,
        }));
    final speech = await h.client.textToSpeech.createStreamToken();
    expect(h.api.last.method, 'POST');
    expect(h.api.last.url.path, '/v1/text-to-speech/stream-tokens');
    expect(h.api.last.body, isEmpty);
    expect(speech.token, 'est_example');
    expect(speech.expiresAt, DateTime.utc(2026, 12, 27, 9, 31));
    expect(speech.expiresIn, 60);

    final text = await h.client.speechToText.createStreamTokenWithResponse();
    expect(h.api.last.url.path, '/v1/speech-to-text/stream-tokens');
    expect(text.parse().token, 'est_example');
  });

  test('widget tickets send the visitor, channel and lifetime', () async {
    final h = makeClient((_, __) =>
        ok({'ticket': 'wtk_example', 'expiresAt': '2026-10-19T09:30:00.000Z'}));
    final ticket = await h.client.widgets.createTicket(
      'wdg_a1B2',
      user: const WidgetUser(id: 'user_8431'),
      ttlSeconds: 120,
    );
    expect(h.api.last.url.path, '/v1/widgets/wdg_a1B2/tickets');
    expect(jsonBody(h.api.last.body), {
      'user': {'id': 'user_8431'},
      'ttlSeconds': 120,
    });
    expect(ticket.ticket, 'wtk_example');
    expect(ticket.expiresAt, DateTime.utc(2026, 10, 19, 9, 30));

    await h.client.widgets.createTicket('wdg_a1B2');
    expect(jsonBody(h.api.last.body), isEmpty);
    expect(() => h.client.widgets.createTicket(' '),
        throwsA(isA<UsageException>()));
  });

  test('agent sessions: start, get and end', () async {
    final session = {
      'id': 'session-1',
      'agentId': 'agent-1',
      'channel': 'chat',
      'status': 'active',
      'startedAt': '2026-11-07T10:00:00.000Z',
      'endedAt': null,
    };
    final h = makeClient((request, _) {
      if (request.url.path.endsWith('/sessions')) {
        return ok({
          ...session,
          'token': 'room-token',
          'wsUrl': 'wss://rooms.example.com',
          'greeting': 'Hello!',
        });
      }
      if (request.url.path.endsWith('/end')) {
        return ok({
          ...session,
          'status': 'ended',
          'endedAt': '2026-11-07T10:05:00.000Z',
        });
      }
      return ok(session);
    });
    final started = await h.client.agents.sessions
        .start('agent-1', channel: AgentChannel.chat);
    expect(h.api.last.method, 'POST');
    expect(h.api.last.url.path, '/v1/agents/agent-1/sessions');
    expect(jsonBody(h.api.last.body), {'channel': 'chat'});
    expect(started.token, 'room-token');
    expect(started.greeting, 'Hello!');
    expect(started.channel, AgentChannel.chat);

    await h.client.agents.sessions.start('agent-1');
    expect(jsonBody(h.api.last.body), isEmpty);

    final got = await h.client.agents.sessions.get('agent-1', started.id);
    expect(h.api.last.method, 'GET');
    expect(h.api.last.url.path, '/v1/agents/agent-1/sessions/session-1');
    expect(got.status, AgentSessionStatus.active);

    final ended = await h.client.agents.sessions.end('agent-1', started.id);
    expect(h.api.last.method, 'POST');
    expect(h.api.last.url.path, '/v1/agents/agent-1/sessions/session-1/end');
    expect(ended.status, AgentSessionStatus.ended);
    expect(ended.endedAt, DateTime.utc(2026, 11, 7, 10, 5));
  });

  group('agent management', () {
    http.Response agent(http.Request request, int _) =>
        request.method == 'GET' && request.url.path == '/v1/agents'
            ? ok({'items': <Object>[], 'total': 0})
            : ok({'id': 'agent-1', 'name': 'Sales assistant'});

    test('create sends the camelCase fields as given', () async {
      final h = makeClient(agent);
      final created = await h.client.agents.create(const CreateAgentParams(
        name: 'Sales assistant',
        systemPrompt: 'You are a friendly sales assistant.',
        voices: [
          {'voiceId': 'v1', 'language': 'ar'},
        ],
        llmModel: 'model-1',
      ));
      expect(h.api.last.method, 'POST');
      expect(h.api.last.url.path, '/v1/agents');
      expect(jsonBody(h.api.last.body), {
        'name': 'Sales assistant',
        'systemPrompt': 'You are a friendly sales assistant.',
        'voices': [
          {'voiceId': 'v1', 'language': 'ar'},
        ],
        'llmModel': 'model-1',
      });
      expect(h.api.last.headers['idempotency-key'], isNotNull);
      expect(created.id, 'agent-1');
    });

    test('update with only a name sends exactly that name', () async {
      final h = makeClient(agent);
      await h.client.agents
          .update('agent-1', const UpdateAgentParams(name: 'Support'));
      expect(h.api.last.method, 'PATCH');
      expect(h.api.last.url.path, '/v1/agents/agent-1');
      expect(h.api.last.body, '{"name":"Support"}');
      expect(h.api.last.headers, isNot(contains('idempotency-key')));
    });

    test('list with status and q sends exactly those two', () async {
      final h = makeClient(agent);
      final page = await h.client.agents.list(status: 'archived', q: 'sales');
      expect(h.api.last.url.path, '/v1/agents');
      expect(
          h.api.last.url.queryParameters, {'status': 'archived', 'q': 'sales'});
      expect(page.items, isEmpty);
      await h.client.agents.list(offset: 20, limit: 10);
      expect(h.api.last.url.queryParameters, {'offset': '20', 'limit': '10'});
      await h.client.agents.list();
      expect(h.api.last.url.query, isEmpty);
    });

    test('get, compare, duplicate, archive and restore', () async {
      final h = makeClient(agent);
      await h.client.agents.get('agent-1');
      expect((h.api.last.method, h.api.last.url.path),
          ('GET', '/v1/agents/agent-1'));
      await h.client.agents.compare(['agent-1', 'agent-2']);
      expect((h.api.last.method, h.api.last.url.path),
          ('GET', '/v1/agents/compare'));
      expect(h.api.last.url.queryParameters, {'ids': 'agent-1,agent-2'});
      await h.client.agents.duplicate('agent-1', name: 'Support (Arabic)');
      expect((h.api.last.method, h.api.last.url.path),
          ('POST', '/v1/agents/agent-1/duplicate'));
      expect(jsonBody(h.api.last.body), {'name': 'Support (Arabic)'});
      await h.client.agents.archive('agent-1');
      expect((h.api.last.method, h.api.last.url.path),
          ('POST', '/v1/agents/agent-1/archive'));
      await h.client.agents.restore('agent-1');
      expect((h.api.last.method, h.api.last.url.path),
          ('POST', '/v1/agents/agent-1/restore'));
    });
  });

  group('agent conversations and test runs', () {
    http.Response respond(http.Request request, int _) {
      final path = request.url.path;
      if (path.endsWith('/transcript') || path.endsWith('/test-runs')) {
        return ok(<Object>[]);
      }
      if (path.endsWith('/conversations')) {
        return ok({'items': <Object>[], 'total': 0});
      }
      if (path.endsWith('/recording')) {
        return ok({'url': 'https://storage.example.com/r.wav?sig=x'});
      }
      return ok({'id': 'x'});
    }

    test('conversations list sends only the paging that was set', () async {
      final h = makeClient(respond);
      final page = await h.client.agents.conversations
          .list('agent-1', offset: 20, limit: 10);
      expect((h.api.last.method, h.api.last.url.path),
          ('GET', '/v1/agents/agent-1/conversations'));
      expect(h.api.last.url.queryParameters, {'offset': '20', 'limit': '10'});
      expect(page.items, isEmpty);
      await h.client.agents.conversations.list('agent-1');
      expect(h.api.last.url.query, isEmpty);
    });

    test('get, transcript and recording', () async {
      final h = makeClient(respond);
      await h.client.agents.conversations.get('agent-1', 'session-1');
      expect((h.api.last.method, h.api.last.url.path),
          ('GET', '/v1/agents/agent-1/conversations/session-1'));
      final messages = await h.client.agents.conversations
          .transcript('agent-1', 'session-1');
      expect(h.api.last.url.path,
          '/v1/agents/agent-1/conversations/session-1/transcript');
      expect(h.api.last.url.query, isEmpty);
      expect(messages, isEmpty);
      await h.client.agents.conversations.transcript('agent-1', 'session-1',
          limit: 50, before: '2026-11-02T10:00:00.000Z');
      expect(h.api.last.url.queryParameters,
          {'limit': '50', 'before': '2026-11-02T10:00:00.000Z'});
      final link =
          await h.client.agents.conversations.recording('agent-1', 'session-1');
      expect((h.api.last.method, h.api.last.url.path),
          ('GET', '/v1/agents/agent-1/conversations/session-1/recording'));
      expect(link.url, startsWith('https://'));
    });

    test('test runs list and get', () async {
      final h = makeClient(respond);
      final runs = await h.client.agents.testRuns.list('agent-1', limit: 5);
      expect((h.api.last.method, h.api.last.url.path),
          ('GET', '/v1/agents/agent-1/test-runs'));
      expect(h.api.last.url.queryParameters, {'limit': '5'});
      expect(runs, isEmpty);
      await h.client.agents.testRuns.get('agent-1', 'run_1');
      expect((h.api.last.method, h.api.last.url.path),
          ('GET', '/v1/agents/agent-1/test-runs/run_1'));
    });
  });

  group('agent knowledge and tools', () {
    http.Response respond(http.Request request, int _) {
      final path = request.url.path;
      if (request.method == 'GET' && path.endsWith('/knowledge')) {
        return ok(<Object>[]);
      }
      if (request.method == 'GET' &&
          const ['/v1/tools', '/v1/secrets', '/v1/auth-connections']
              .contains(path)) {
        return ok({'items': <Object>[], 'total': 0});
      }
      return ok({'id': 'x', 'system': <Object>[], 'attached': <Object>[]});
    }

    test('knowledge sends the camelCase fields that were set', () async {
      final h = makeClient(respond);
      final items = await h.client.agents.knowledge.list('agent-1');
      expect((h.api.last.method, h.api.last.url.path),
          ('GET', '/v1/agents/agent-1/knowledge'));
      expect(items, isEmpty);
      await h.client.agents.knowledge
          .addText('agent-1', name: 'Prices', content: 'Plan A');
      expect((h.api.last.method, h.api.last.url.path),
          ('POST', '/v1/agents/agent-1/knowledge/text'));
      expect(
          jsonBody(h.api.last.body), {'name': 'Prices', 'content': 'Plan A'});
      await h.client.agents.knowledge.addWeb('agent-1',
          url: 'https://example.com/docs', type: 'website', maxUrls: 5);
      expect(jsonBody(h.api.last.body), {
        'url': 'https://example.com/docs',
        'type': 'website',
        'maxUrls': 5,
      });
      await h.client.agents.knowledge.setRag('agent-1', enabled: false);
      expect((h.api.last.method, h.api.last.url.path),
          ('PATCH', '/v1/agents/agent-1/rag'));
      expect(h.api.last.body, '{"enabled":false}');
    });

    test('agent tools: attach, detach and assignments', () async {
      final h = makeClient(respond);
      await h.client.agents.tools.list('agent-1');
      expect((h.api.last.method, h.api.last.url.path),
          ('GET', '/v1/agents/agent-1/tools'));
      await h.client.agents.tools.attach('agent-1', ['tl_1', 'tl_2']);
      expect((h.api.last.method, h.api.last.url.path),
          ('POST', '/v1/agents/agent-1/tools/attach'));
      expect(jsonBody(h.api.last.body), {
        'toolIds': ['tl_1', 'tl_2'],
      });
      await h.client.agents.tools.detach('agent-1', ['tl_1']);
      expect(h.api.last.url.path, '/v1/agents/agent-1/tools/detach');
      await h.client.agents.tools.setAssignments('agent-1', 'tl_1', []);
      expect((h.api.last.method, h.api.last.url.path),
          ('PUT', '/v1/agents/agent-1/tools/tl_1/assignments'));
      expect(jsonBody(h.api.last.body), {'assignments': <Object>[]});
    });

    test('workspace tools send only the fields that were set', () async {
      final h = makeClient(respond);
      await h.client.tools.list();
      expect(h.api.last.url.query, isEmpty);
      await h.client.tools.createWebhook(name: 'Ping', webhook: {
        'target': {'url': 'https://api.example.com/ping', 'method': 'POST'},
      });
      expect((h.api.last.method, h.api.last.url.path),
          ('POST', '/v1/tools/webhook'));
      expect(jsonBody(h.api.last.body), {
        'name': 'Ping',
        'webhook': {
          'target': {'url': 'https://api.example.com/ping', 'method': 'POST'},
        },
      });
      await h.client.tools.createOpenApi(
          name: 'Orders',
          url: 'https://api.example.com/o.json',
          baseUrlOverride: 'https://api.example.com');
      expect(jsonBody(h.api.last.body), {
        'name': 'Orders',
        'baseUrlOverride': 'https://api.example.com',
        'url': 'https://api.example.com/o.json',
      });
      await h.client.tools
          .previewOpenApi(url: 'https://api.example.com/o.json');
      expect((h.api.last.method, h.api.last.url.path),
          ('POST', '/v1/tools/openapi/preview'));
      expect(
          jsonBody(h.api.last.body), {'url': 'https://api.example.com/o.json'});
      await h.client.secrets.list(limit: 5);
      expect(h.api.last.url.path, '/v1/secrets');
      expect(h.api.last.url.queryParameters, {'limit': '5'});
      await h.client.authConnections.list();
      expect(h.api.last.url.path, '/v1/auth-connections');
    });
  });

  group('agent workflow, client tools, presets and variables', () {
    http.Response respond(http.Request request, int _) {
      final path = request.url.path;
      if (path.contains('/client-tools') ||
          path.contains('/greeting-presets') ||
          path.endsWith('/variable-usage')) {
        return ok(<Object>[]); // these answer with the whole list
      }
      return ok({'id': 'agent-1', 'document': null, 'revision': 0});
    }

    test('workflow: the document goes as JSON text, as written', () async {
      final h = makeClient(respond);
      await h.client.agents.workflow.get('agent-1');
      expect((h.api.last.method, h.api.last.url.path),
          ('GET', '/v1/agents/agent-1/workflow'));
      await h.client.agents.workflow.saveDraft(
          'agent-1',
          {
            'workflow': {
              'nodes': <String, Object?>{},
              'edges': <String, Object?>{},
            },
          },
          revision: 3);
      expect((h.api.last.method, h.api.last.url.path),
          ('PUT', '/v1/agents/agent-1/workflow/draft'));
      expect(jsonBody(h.api.last.body), {
        'document': '{"workflow":{"nodes":{},"edges":{}}}',
        'revision': 3,
      });
      await h.client.agents.workflow.publish('agent-1', revision: 3);
      expect((h.api.last.method, h.api.last.url.path),
          ('POST', '/v1/agents/agent-1/workflow/publish'));
      expect(jsonBody(h.api.last.body), {'revision': 3});
      await h.client.agents.workflow.discard('agent-1');
      expect((h.api.last.method, h.api.last.url.path, h.api.last.body),
          ('POST', '/v1/agents/agent-1/workflow/discard', ''));
      await h.client.agents.workflow.remove('agent-1');
      expect((h.api.last.method, h.api.last.url.path),
          ('DELETE', '/v1/agents/agent-1/workflow'));
    });

    test('client tools send only the fields that were set', () async {
      final h = makeClient(respond);
      final listed = await h.client.agents.clientTools.list('agent-1');
      expect(listed, isEmpty);
      await h.client.agents.clientTools.create('agent-1',
          name: 'close_cart', description: 'Closes it', parameters: []);
      expect((h.api.last.method, h.api.last.url.path),
          ('POST', '/v1/agents/agent-1/client-tools'));
      expect(jsonBody(h.api.last.body), {
        'name': 'close_cart',
        'description': 'Closes it',
        'parameters': <Object>[]
      });
      await h.client.agents.clientTools.update('agent-1', 'open_cart',
          newName: 'show_cart', expectsResponse: false, assignments: []);
      expect((h.api.last.method, h.api.last.url.path),
          ('PATCH', '/v1/agents/agent-1/client-tools/open_cart'));
      expect(jsonBody(h.api.last.body), {
        'name': 'show_cart',
        'expectsResponse': false,
        'assignments': <Object>[]
      });
      await h.client.agents.clientTools
          .update('agent-1', 'open_cart', timeoutSeconds: 30);
      expect(jsonBody(h.api.last.body), {'timeoutSeconds': 30});
      await h.client.agents.clientTools.remove('agent-1', 'open_cart');
      expect((h.api.last.method, h.api.last.url.path),
          ('DELETE', '/v1/agents/agent-1/client-tools/open_cart'));
    });

    test('greeting presets keep texts as written; variables rename', () async {
      final h = makeClient(respond);
      await h.client.agents.greetingPresets.list('agent-1');
      expect((h.api.last.method, h.api.last.url.path),
          ('GET', '/v1/agents/agent-1/greeting-presets'));
      await h.client.agents.greetingPresets
          .put('agt_1', 'returning', texts: {'ar': 'أهلا'});
      expect((h.api.last.method, h.api.last.url.path),
          ('PUT', '/v1/agents/agt_1/greeting-presets/returning'));
      expect(jsonBody(h.api.last.body), {
        'texts': {'ar': 'أهلا'},
      });
      expect(h.api.last.headers, isNot(contains('idempotency-key')));
      await h.client.agents.greetingPresets.put('agent-1', 'vip',
          texts: {'ar_eg': 'أهلا {{ customer_name }}', 'en': 'Hi'},
          isDefault: true);
      expect(jsonBody(h.api.last.body), {
        'texts': {'ar_eg': 'أهلا {{ customer_name }}', 'en': 'Hi'},
        'isDefault': true,
      });
      await h.client.agents.greetingPresets.remove('agent-1', 'returning');
      expect((h.api.last.method, h.api.last.url.path),
          ('DELETE', '/v1/agents/agent-1/greeting-presets/returning'));
      final usage = await h.client.agents.variables.usage('agent-1');
      expect(usage, isEmpty);
      expect(h.api.last.url.path, '/v1/agents/agent-1/variable-usage');
      await h.client.agents.variables
          .rename('agent-1', 'customer_name', to: 'caller_name');
      expect((h.api.last.method, h.api.last.url.path),
          ('POST', '/v1/agents/agent-1/variables/customer_name/rename'));
      expect(jsonBody(h.api.last.body), {'to': 'caller_name'});
    });
  });

  test('widget, agent voices and language models', () async {
    final h = makeClient((request, _) => switch (request.url.path) {
          '/v1/agent-voices' => ok({'items': <Object>[], 'total': 0}),
          '/v1/llm/models' => ok(<Object>[]),
          _ => ok({'model': 'gpt-4o'}),
        });
    await h.client.agents.widget.get('agt_1');
    expect((h.api.last.method, h.api.last.url.path, h.api.last.body),
        ('GET', '/v1/agents/agt_1/widget', ''));
    await h.client.agentVoices.list(dialect: 'emirati');
    expect(h.api.last.url.path, '/v1/agent-voices');
    expect(h.api.last.url.queryParameters, {'dialect': 'emirati'});
    await h.client.agentVoices.list(offset: 20, limit: 10, q: 'huda');
    expect(h.api.last.url.queryParameters,
        {'offset': '20', 'limit': '10', 'q': 'huda'});
    final models = await h.client.llm.models();
    expect(models, isEmpty);
    expect((h.api.last.method, h.api.last.url.path, h.api.last.url.query),
        ('GET', '/v1/llm/models', ''));
    await h.client.llm.estimate(model: 'gpt-4o');
    expect(h.api.last.url.path, '/v1/llm/estimate');
    expect(h.api.last.url.queryParameters, {'model': 'gpt-4o'});
    for (final r in h.api.requests) {
      expect(r.headers, isNot(contains('idempotency-key')));
    }
  });

  test('deletes return the result', () async {
    final h = makeClient((_, __) => ok({'deleted': true}));
    final deleted = await h.client.soundCleaning.jobs.delete(jobId);
    expect(h.api.last.method, 'DELETE');
    expect(h.api.last.url.path, '/v1/sound-cleaning/jobs/$jobId');
    expect(deleted.deleted, isTrue);
    expect(deleted.alreadyDeleted, isFalse);
  });
}
