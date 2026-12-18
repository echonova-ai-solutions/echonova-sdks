// Downloads of signed links: no credentials, expired links, retries, and
// jobs.download getting a fresh link first.
@TestOn('vm')
library;

import 'dart:async';
import 'dart:io';

import 'package:echonova_ai/echonova_ai.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:test/test.dart';

import '../support/rest.dart';

http.Response audio([List<int> bytes = const [1, 2, 3]]) =>
    http.Response.bytes(bytes, 200, headers: {'content-type': 'audio/wav'});

void main() {
  test('sends no API key and no default headers', () async {
    final h = makeClient((_, __) => ok(jobJson()),
        download: (_, __) => audio(), defaultHeaders: {'X-App': 'demo'});
    final bytes = await h.client.download(signedUrl);
    expect(bytes, [1, 2, 3]);
    final request = h.downloads.last;
    expect(request.url.toString(), signedUrl);
    expect(request.headers.keys.map((k) => k.toLowerCase()),
        isNot(contains('authorization')));
    expect(request.headers.keys.map((k) => k.toLowerCase()),
        isNot(contains('x-app')));
    expect(request.headers['user-agent'], startsWith('echonova-dart/'));
    expect(h.api.requests, isEmpty);
  });

  test('sends no proxy credentials either', () async {
    var authCalls = 0;
    final h = makeClient(
      (_, __) => ok(jobJson()),
      download: (_, __) => audio(),
      proxy: true,
      auth: () {
        authCalls++;
        return {'Authorization': 'Bearer app-session', 'Cookie': 'sid=1'};
      },
    );
    await h.client.download(signedUrl);
    expect(h.downloads.last.headers.keys.map((k) => k.toLowerCase()),
        isNot(anyOf(contains('authorization'), contains('cookie'))));
    expect(authCalls, 0);
  });

  test('an expired link says so, without its signature', () async {
    final h = makeClient((_, __) => ok(jobJson()),
        download: (_, __) => http.Response(
            '<Error><Code>AuthenticationFailed</Code></Error>', 403));
    await expectLater(
      h.client.download(signedUrl),
      throwsA(isA<DownloadExpiredException>()
          .having(
              (e) => e.url, 'url', 'https://storage.example.com/tts/out.wav')
          .having((e) => e.toString(), 'toString', isNot(contains('sig=')))
          .having((e) => e.toString(), 'toString',
              isNot(contains('AuthenticationFailed')))),
    );
    expect(h.downloads.requests, hasLength(1));
  });

  test('transient storage errors are retried', () async {
    final h = makeClient((_, __) => ok(jobJson()),
        download: (_, index) => switch (index) {
              0 => throw http.ClientException('Connection reset'),
              1 => http.Response('busy', 503),
              _ => audio(),
            });
    expect(await h.client.download(signedUrl), [1, 2, 3]);
    expect(h.downloads.requests, hasLength(3));
    expect(h.time.sleeps, hasLength(2));
  });

  test('a missing file is not retried and its body is not kept', () async {
    final h = makeClient((_, __) => ok(jobJson()),
        download: (_, __) => http.Response(
            '<Error>BlobNotFound sig=REDACTED</Error>', 404,
            reasonPhrase: 'The specified blob does not exist.'));
    await expectLater(
      h.client.download(signedUrl),
      throwsA(isA<NotFoundException>()
          .having((e) => e.rawBody, 'rawBody', isNull)
          .having((e) => e.message, 'message',
              contains('https://storage.example.com/tts/out.wav'))
          .having((e) => e.message, 'message', isNot(contains('sig=')))),
    );
    expect(h.downloads.requests, hasLength(1));
  });

  test('storage errors after the retries are server errors', () async {
    final h = makeClient((_, __) => ok(jobJson()),
        download: (_, __) => http.Response('oops', 500));
    await expectLater(
        h.client.download(signedUrl), throwsA(isA<ServerException>()));
    expect(h.downloads.requests, hasLength(3));
  });

  test('a missing or invalid link is a usage error', () async {
    final h = makeClient((_, __) => ok(jobJson()));
    expect(() => h.client.download(''), throwsA(isA<UsageException>()));
    expect(() => h.client.download('/relative/path'),
        throwsA(isA<UsageException>()));
  });

  group('jobs.download', () {
    test('gets the job for a fresh link first', () async {
      final h = makeClient(
        (_, __) => ok(jobJson(audioUrl: signedUrl)),
        download: (_, __) => audio([9, 9]),
      );
      final bytes = await h.client.textToSpeech.jobs.download(jobId);
      expect(bytes, [9, 9]);
      expect(h.api.last.url.path, '/v1/text-to-speech/jobs/$jobId');
      expect(h.downloads.last.url.toString(), signedUrl);
      expect(h.downloads.last.headers['authorization'], isNull);
    });

    test('Sound Cleaning uses the output link', () async {
      final h = makeClient(
        (_, __) => ok(jobJson(outputUrl: signedUrl)),
        download: (_, __) => audio([7]),
      );
      expect(await h.client.soundCleaning.jobs.download(jobId), [7]);
      expect(h.api.last.url.path, '/v1/sound-cleaning/jobs/$jobId');
    });

    test('of an unfinished or failed job', () async {
      final pending = makeClient((_, __) => ok(jobJson(status: 'processing')));
      await expectLater(pending.client.textToSpeech.jobs.download(jobId),
          throwsA(isA<UsageException>()));
      final failed =
          makeClient((_, __) => ok(jobJson(status: 'failed', error: 'x')));
      await expectLater(failed.client.soundCleaning.jobs.download(jobId),
          throwsA(isA<JobFailedException>()));
      expect(failed.downloads.requests, isEmpty);
    });
  });

  group('downloadTo', () {
    late Directory dir;
    setUp(() async {
      dir = await Directory.systemTemp.createTemp('echonova_download_');
    });
    tearDown(() => dir.delete(recursive: true));

    test('writes the file', () async {
      final h = makeClient((_, __) => ok(jobJson()),
          download: (_, __) => audio([1, 2, 3, 4]));
      final path = await h.client.downloadTo(signedUrl, '${dir.path}/a.wav');
      expect(path, '${dir.path}/a.wav');
      expect(File(path).readAsBytesSync(), [1, 2, 3, 4]);
      expect(dir.listSync(), hasLength(1));
    });

    test('into a folder, with the link\'s file name', () async {
      final h =
          makeClient((_, __) => ok(jobJson()), download: (_, __) => audio());
      final path = await h.client.downloadTo(signedUrl, dir.path);
      expect(path, '${dir.path}/out.wav');
      expect(File(path).existsSync(), isTrue);
    });

    for (final name in [
      'x.wav%3A%24DATA',
      'C%3Aout.wav',
      'a%00b.wav',
      'a%0Ab.wav',
      'a%1Bb.wav',
      'a%7Fb.wav',
      'a%C2%85b.wav',
      '..',
      'a%2F..%2Fb.wav',
      'a%5Cb.wav',
      'a%FFb.wav',
      '.npmrc',
      '.env',
    ]) {
      test('into a folder, a link named $name falls back to "download"',
          () async {
        final h =
            makeClient((_, __) => ok(jobJson()), download: (_, __) => audio());
        final path = await h.client
            .downloadTo('https://storage.example.com/tts/$name', dir.path);
        expect(path, '${dir.path}/download');
        expect(dir.listSync().map((e) => e.path), ['${dir.path}/download']);
      });
    }

    test('a retried download restarts the file', () async {
      final h = makeClient((_, __) => ok(jobJson()),
          download: (_, index) =>
              index == 0 ? http.Response('busy', 503) : audio([5, 6]));
      final path = await h.client.downloadTo(signedUrl, '${dir.path}/b.wav');
      expect(File(path).readAsBytesSync(), [5, 6]);
    });

    test('a failed download leaves no file', () async {
      final h = makeClient((_, __) => ok(jobJson()),
          download: (_, __) => http.Response('expired', 403));
      await expectLater(h.client.downloadTo(signedUrl, '${dir.path}/c.wav'),
          throwsA(isA<DownloadExpiredException>()));
      expect(dir.listSync(), isEmpty);
    });

    test('jobs.downloadTo', () async {
      final h = makeClient((_, __) => ok(jobJson(audioUrl: signedUrl)),
          download: (_, __) => audio([3]));
      final path = await h.client.textToSpeech.jobs
          .downloadTo(jobId, '${dir.path}/job.wav');
      expect(File(path).readAsBytesSync(), [3]);
    });
  });

  group('an existing file in a folder', () {
    late Directory dir;
    setUp(() async {
      dir = await Directory.systemTemp.createTemp('echonova_overwrite_');
    });
    tearDown(() => dir.delete(recursive: true));

    test('in a folder, is not replaced and nothing is sent', () async {
      final existing = File('${dir.path}/out.wav')..writeAsStringSync('keep');
      final h =
          makeClient((_, __) => ok(jobJson()), download: (_, __) => audio());
      await expectLater(
        h.client.downloadTo(signedUrl, dir.path),
        throwsA(isA<UsageException>()
            .having((e) => e.message, 'message', contains(existing.path))
            .having((e) => e.message, 'message', contains('overwrite: true'))),
      );
      expect(existing.readAsStringSync(), 'keep');
      expect(dir.listSync(), hasLength(1));
      expect(h.downloads.requests, isEmpty);
    });

    test('is not protected when you name the file path: it is replaced',
        () async {
      final existing = File('${dir.path}/speech.wav')..writeAsStringSync('old');
      final h =
          makeClient((_, __) => ok(jobJson()), download: (_, __) => audio([8]));
      expect(
          await h.client.downloadTo(signedUrl, existing.path), existing.path);
      expect(existing.readAsBytesSync(), [8]);
      expect(dir.listSync(), hasLength(1));
    });

    test('is replaced with overwrite: true', () async {
      File('${dir.path}/out.wav').writeAsStringSync('old');
      final h = makeClient((_, __) => ok(jobJson()),
          download: (_, __) => audio([4, 5]));
      final path =
          await h.client.downloadTo(signedUrl, dir.path, overwrite: true);
      expect(path, '${dir.path}/out.wav');
      expect(File(path).readAsBytesSync(), [4, 5]);
      expect(dir.listSync(), hasLength(1));
    });

    test('that appears during the download is not replaced', () async {
      final target = File('${dir.path}/out.wav');
      final h = makeClient((_, __) => ok(jobJson()), download: (_, __) {
        target.writeAsStringSync('written meanwhile');
        return audio();
      });
      await expectLater(h.client.downloadTo(signedUrl, dir.path),
          throwsA(isA<UsageException>()));
      expect(target.readAsStringSync(), 'written meanwhile');
      expect(dir.listSync(), hasLength(1)); // no temporary file left
    });

    test('jobs.downloadTo passes overwrite on', () async {
      // The link's file name, in the folder.
      final target = File('${dir.path}/out.wav')..writeAsStringSync('old');
      final h = makeClient(
          (_, __) => ok(jobJson(audioUrl: signedUrl, outputUrl: signedUrl)),
          download: (_, __) => audio([3]));
      await expectLater(h.client.textToSpeech.jobs.downloadTo(jobId, dir.path),
          throwsA(isA<UsageException>()));
      await h.client.textToSpeech.jobs
          .downloadTo(jobId, dir.path, overwrite: true);
      await h.client.soundCleaning.jobs
          .downloadTo(jobId, dir.path, overwrite: true);
      expect(target.readAsBytesSync(), [3]);
    });
  });

  group('limits', () {
    late Directory dir;
    setUp(() async {
      dir = await Directory.systemTemp.createTemp('echonova_limits_');
    });
    tearDown(() => dir.delete(recursive: true));

    // A client whose downloads stream [body] with an optional declared
    // length.
    ({EchoNova client, int Function() requests}) streamingClient(
      Stream<List<int>> Function() body, {
      int? contentLength,
      int maxResponseBytes = 64 * 1024 * 1024,
      Duration? downloadTimeout = const Duration(minutes: 10),
    }) {
      var requests = 0;
      final downloads = MockClient.streaming((request, _) async {
        requests++;
        return http.StreamedResponse(body(), 200, contentLength: contentLength);
      });
      final client = EchoNova(
        apiKey: testKey,
        downloadHttpClient: downloads,
        maxResponseBytes: maxResponseBytes,
        downloadTimeout: downloadTimeout,
      );
      addTearDown(client.close);
      return (client: client, requests: () => requests);
    }

    // An endless body of 1 KiB chunks that records how much was read and
    // whether the reader cancelled.
    ({
      Stream<List<int>> Function() body,
      int Function() pulled,
      bool Function() cancelled
    }) endless({Duration? every}) {
      var pulled = 0;
      var cancelled = false;
      Stream<List<int>> body() {
        late StreamController<List<int>> controller;
        controller = StreamController<List<int>>(
          onListen: () async {
            while (!cancelled) {
              pulled++;
              controller.add(List.filled(every == null ? 1024 : 1, 1));
              await Future<void>.delayed(every ?? Duration.zero);
            }
          },
          onCancel: () {
            cancelled = true;
            unawaited(controller.close());
          },
        );
        return controller.stream;
      }

      return (body: body, pulled: () => pulled, cancelled: () => cancelled);
    }

    test('defaults: 64 MiB in memory, 10 minutes per download', () {
      final client = EchoNova(apiKey: testKey);
      addTearDown(client.close);
      expect(client.maxResponseBytes, 64 * 1024 * 1024);
      expect(client.downloadTimeout, const Duration(minutes: 10));
    });

    test('into memory, past maxResponseBytes, stops and is not retried',
        () async {
      final server = endless();
      final h = streamingClient(server.body, maxResponseBytes: 10000);
      await expectLater(
        h.client.download(signedUrl),
        throwsA(isA<ProtocolException>()
            .having((e) => e.rule, 'rule', 'response_too_large')
            .having((e) => e.message, 'message', contains('maxResponseBytes'))
            .having((e) => e.message, 'message', isNot(contains('sig=')))),
      );
      expect(server.cancelled(), isTrue);
      expect(server.pulled(), lessThanOrEqualTo(12));
      expect(h.requests(), 1);
    });

    test('a declared length past maxResponseBytes is refused unread', () async {
      final server = endless();
      final h = streamingClient(server.body,
          contentLength: 1024 * 1024, maxResponseBytes: 10000);
      await expectLater(
          h.client.download(signedUrl), throwsA(isA<ProtocolException>()));
      expect(server.pulled(), lessThanOrEqualTo(1));
      expect(server.cancelled(), isTrue);
    });

    test('a download to a file is not capped', () async {
      final h = makeClient((_, __) => ok(jobJson()),
          download: (_, __) => audio(List.filled(5000, 1)),
          maxResponseBytes: 1000);
      final path = await h.client.downloadTo(signedUrl, '${dir.path}/a.wav');
      expect(File(path).lengthSync(), 5000);
    });

    test('past downloadTimeout, a total timeout that leaves no file', () async {
      final server = endless(every: const Duration(milliseconds: 5));
      final h = streamingClient(server.body,
          downloadTimeout: const Duration(milliseconds: 150));
      await expectLater(
        h.client.downloadTo(signedUrl, '${dir.path}/slow.wav'),
        throwsA(isA<APITimeoutException>()
            .having((e) => e.kind, 'kind', TimeoutKind.total)
            .having((e) => e.message, 'message', contains('downloadTimeout'))
            .having((e) => e.message, 'message', isNot(contains('sig=')))),
      );
      expect(server.cancelled(), isTrue);
      expect(dir.listSync(), isEmpty);
      expect(h.requests(), 1);
    });

    test('downloadTimeout: null turns the deadline off', () async {
      final h = makeClient((_, __) => ok(jobJson()),
          download: (_, __) => audio(), downloadTimeout: null);
      expect(h.client.downloadTimeout, isNull);
      expect(await h.client.download(signedUrl), [1, 2, 3]);
    });

    test('bad values are refused', () {
      expect(() => EchoNova(apiKey: testKey, maxResponseBytes: 0),
          throwsArgumentError);
      expect(() => EchoNova(apiKey: testKey, downloadTimeout: Duration.zero),
          throwsArgumentError);
    });

    test('withOptions keeps them', () {
      final client = EchoNova(
          apiKey: testKey,
          maxResponseBytes: 1000,
          downloadTimeout: const Duration(seconds: 5));
      addTearDown(client.close);
      final copy = client.withOptions(maxRetries: 0);
      expect(copy.maxResponseBytes, 1000);
      expect(copy.downloadTimeout, const Duration(seconds: 5));
    });
  });
}
