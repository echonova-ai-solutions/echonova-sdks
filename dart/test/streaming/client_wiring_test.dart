// The client opens streams with its own URL, credentials, default headers and
// the proxy stream query.
@TestOn('vm')
library;

import 'package:echonova_ai/echonova_ai.dart';
import 'package:test/test.dart';

import 'helpers.dart';
import 'mock_server.dart';

Uri _httpBase(MockServer server) => server.url.replace(scheme: 'http');

void main() {
  late MockServer server;

  setUp(() async {
    server = await startServer();
  });

  test('textToSpeech.connect uses the key, default headers and User-Agent',
      () async {
    final client = EchoNova(
      apiKey: 'ek_test',
      baseUrl: _httpBase(server),
      defaultHeaders: {'X-Trace': 't-1'},
    );
    addTearDown(client.close);
    final tts = await client.textToSpeech.connect(voiceId: 'v1', speed: 1.2);
    final result = await tts.synthesize('Hello').result;
    await tts.close();
    expect(result.outcome, SynthesisOutcome.completed);
    final headers = server.attempts.first.headers;
    expect(headers['authorization'], 'Bearer ek_test');
    expect(headers['x-trace'], 't-1');
    expect(headers['user-agent'], startsWith('echonova-dart/'));
    expect(server.attempts.first.path, '/v1/text-to-speech/stream');
  });

  test('normalize and expressiveness: session defaults, per call and speak',
      () async {
    final client = EchoNova(apiKey: 'ek_test', baseUrl: _httpBase(server));
    addTearDown(client.close);
    final tts = await client.textToSpeech
        .connect(voiceId: 'v1', normalize: true, expressiveness: 1);
    await tts.synthesize('one').result;
    await tts.synthesize('two', normalize: false, expressiveness: 3).result;
    await tts.enqueue('three', expressiveness: 2).result;
    await tts.close();
    await client.textToSpeech
        .speak('four', voiceId: 'v1', normalize: false, expressiveness: 2);
    List<Map<String, Object?>> frames(int conn) => [
          for (final frame in server.ttsConns[conn].received)
            if (frame is Map<String, Object?> && frame['type'] == 'synthesize')
              {
                'text': frame['text'],
                'normalize': frame['normalize'],
                'expressiveness': frame['expressiveness'],
              },
        ];
    expect(frames(0), [
      {'text': 'one', 'normalize': true, 'expressiveness': 1},
      {'text': 'two', 'normalize': false, 'expressiveness': 3},
      {'text': 'three', 'normalize': true, 'expressiveness': 2},
    ]);
    expect(frames(1), [
      {'text': 'four', 'normalize': false, 'expressiveness': 2},
    ]);
  });

  test('textToSpeech.speak returns Audio', () async {
    final client = EchoNova(apiKey: 'ek_test', baseUrl: _httpBase(server));
    addTearDown(client.close);
    final audio = await client.textToSpeech.speak('Hello', voiceId: 'v1');
    expect(audio.sampleRate, server.tts.sampleRate);
    expect(audio.pcm, isNotEmpty);
  });

  test('proxy mode sends the auth hook headers and the stream query', () async {
    final client = EchoNova.proxy(
      baseUrl: _httpBase(server),
      auth: () async => {'Authorization': 'Bearer app-session'},
      streamQuery: () async => {'access_token': 'short-lived'},
    );
    addTearDown(client.close);
    final tts = await client.textToSpeech.connect(voiceId: 'v1');
    await tts.close();
    expect(
        server.attempts.first.headers['authorization'], 'Bearer app-session');
    expect(server.attempts.first.query['access_token'], 'short-lived');
  });

  test('streamKeepalive reaches the stream options', () {
    final direct = EchoNova(apiKey: 'ek_test');
    addTearDown(direct.close);
    expect(direct.streamKeepalive, const Duration(seconds: 30));
    expect(direct.streamOptions().keepalive, const Duration(seconds: 30));

    final quick = EchoNova(
      apiKey: 'ek_test',
      streamKeepalive: const Duration(seconds: 5),
    );
    addTearDown(quick.close);
    expect(quick.streamOptions().keepalive, const Duration(seconds: 5));
    expect(
      quick.withOptions(maxRetries: 0).streamOptions().keepalive,
      const Duration(seconds: 5),
    );

    final off = EchoNova.proxy(
      baseUrl: Uri.parse('https://api.example.com/echonova'),
      auth: () => {},
      streamKeepalive: null,
    );
    addTearDown(off.close);
    expect(off.streamOptions().keepalive, isNull);
    expect(off.withOptions(maxRetries: 1).streamKeepalive, isNull);
  });

  test('streamKeepalive must be positive', () {
    for (final value in [Duration.zero, const Duration(seconds: -1)]) {
      expect(
        () => EchoNova(apiKey: 'ek_test', streamKeepalive: value),
        throwsArgumentError,
      );
      expect(
        () => EchoNova.proxy(
          baseUrl: Uri.parse('https://api.example.com/echonova'),
          auth: () => {},
          streamKeepalive: value,
        ),
        throwsArgumentError,
      );
    }
  });

  test('streamKeepalive pings an idle stream', () async {
    server.tts.idleTimeout = const Duration(milliseconds: 300);
    final client = EchoNova(
      apiKey: 'ek_test',
      baseUrl: _httpBase(server),
      streamKeepalive: const Duration(milliseconds: 50),
    );
    addTearDown(client.close);
    final tts = await client.textToSpeech.connect(voiceId: 'v1');
    await Future<void>.delayed(const Duration(milliseconds: 600));
    expect(tts.isConnected, isTrue); // the pings kept it inside the timeout
    await tts.close();
    final pings = [
      for (final frame in server.ttsConns.first.received)
        if (frame is Map<String, Object?> && frame['type'] == 'ping') frame,
    ];
    expect(pings.length, greaterThanOrEqualTo(4));
  });

  test('an error from the auth or streamQuery hook reaches the caller as is',
      () async {
    final failing = EchoNova.proxy(
      baseUrl: _httpBase(server),
      auth: () => throw StateError('signed out'),
    );
    addTearDown(failing.close);
    await expectLater(
      failing.textToSpeech.connect(voiceId: 'v1'),
      throwsA(isA<StateError>()),
    );
    await expectLater(
      failing.textToSpeech.voices.list(),
      throwsA(isA<StateError>()),
    );
    final noToken = EchoNova.proxy(
      baseUrl: _httpBase(server),
      auth: () => {},
      streamQuery: () => throw StateError('no stream token'),
    );
    addTearDown(noToken.close);
    await expectLater(
      noToken.speechToText.connect(sampleRate: 16000, language: 'ar'),
      throwsA(isA<StateError>()),
    );
    expect(server.attempts, isEmpty); // nothing was sent
  });

  test('speechToText.connect and transcribeStream', () async {
    final client = EchoNova(apiKey: 'ek_test', baseUrl: _httpBase(server));
    addTearDown(client.close);
    final stt = await client.speechToText.connect(
      sampleRate: 16000,
      language: 'ar',
      terminology: const Terminology([Keyword('EchoNova')]),
    );
    expect(stt.sessionId, isNotNull);
    await stt.stop();
    expect(server.sttConns.first.query, containsPair('sample_rate', '16000'));
    expect(server.sttConns.first.query, containsPair('language', 'ar'));

    final events = await client.speechToText
        .transcribeStream(Stream.value(pcm(1)),
            sampleRate: 16000, language: 'en')
        .toList();
    expect(events.whereType<Transcript>(), isNotEmpty);
    expect(server.sttConns[1].query, containsPair('language', 'en'));

    // Without a language, none is sent: the server uses auto.
    final auto = await client.speechToText.connect(sampleRate: 16000);
    expect(auto.language, 'auto');
    await auto.stop();
    await client.speechToText
        .transcribeStream(Stream.value(pcm(1)), sampleRate: 16000)
        .drain<void>();
    for (final conn in server.sttConns.skip(2)) {
      expect(conn.query, isNot(contains('language')));
    }
    expect(server.sttConns, hasLength(4));
  });
}
