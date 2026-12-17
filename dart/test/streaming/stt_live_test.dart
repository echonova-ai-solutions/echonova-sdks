/// The live Speech to Text stream: SttLiveSession and transcribeLive against
/// the mock server.
@TestOn('vm')
library;

import 'dart:async';
import 'dart:typed_data';

import 'package:echonova_ai/echonova_ai.dart';
import 'package:test/test.dart';

import 'helpers.dart';
import 'mock_server.dart';

const ReconnectPolicy fast = ReconnectPolicy(
  initialDelay: Duration(milliseconds: 10),
);

/// 1 second of 16 kHz audio, in bytes.
const int second = 32000;

/// Every event, then the error the stream ended with (if any).
Future<(List<T>, Object?)> collect<T>(Stream<T> stream) async {
  final events = <T>[];
  try {
    await for (final event in stream) {
      events.add(event);
    }
  } on Object catch (error) {
    return (events, error);
  }
  return (events, null);
}

List<String> texts(List<Object> events) => [
      for (final e in events)
        if (e is Transcript) e.text
    ];

List<PartialTranscript> partialsOf(List<Object> events) =>
    events.whereType<PartialTranscript>().toList();

bool isSuffix(Uint8List part, Uint8List whole) {
  if (part.length > whole.length) return false;
  final offset = whole.length - part.length;
  for (var i = 0; i < part.length; i++) {
    if (part[i] != whole[offset + i]) return false;
  }
  return true;
}

void main() {
  late MockServer server;

  setUp(() async {
    server = await startServer();
    server.stt.autoCutSeconds = 100; // no pause unless a test makes one
  });

  Future<SttLiveSession> open({String? language = 'ar'}) async {
    final session = await connectSttLive(
      optionsFor(server),
      sampleRate: 16000,
      language: language,
    );
    addTearDown(session.close);
    return session;
  }

  group('SttLiveSession', () {
    test('uses the live path and takes no terminology', () async {
      final stt = await open();
      expect(server.attempts.single.path, sttLiveStreamPath);
      expect(server.sttConns.single.live, isTrue);
      expect(server.sttConns.single.query, {
        'sample_rate': '16000',
        'language': 'ar',
        'encoding': 'pcm_s16le',
      });
      expect(stt.sessionId, server.sttConns.single.sessionId);
      expect(stt.jobId, server.sttConns.single.jobId);
      expect(stt.state, SttState.open);
      await stt.stop();
      expect(server.sttConns.single.received.map((f) => f['type']), ['stop']);
    });

    test('partials, then finishSentence sends end_segment', () async {
      final stt = await open(language: 'en');
      final events = collect(stt.events);
      await stt.sendAudio(pcm(1.2));
      await stt.finishSentence();
      await stt.sendAudio(pcm(0.6));
      final summary = await stt.stop();
      final (received, error) = await events;
      expect(error, isNull);
      expect(
        server.sttConns.single.received.map((f) => f['type']),
        ['end_segment', 'stop'],
      );
      expect(received.map((e) => e.runtimeType), [
        PartialTranscript,
        PartialTranscript,
        Transcript, // finishSentence
        PartialTranscript,
        Transcript, // stop
        SessionEnded,
        SessionSaved,
      ]);
      final first = partialsOf(received).first;
      expect(first.confirmed, 'sentence 1');
      expect(first.tentative, 'part 1');
      expect(first.language, 'en');
      expect(first.audioSeconds, 0.5);
      expect(first.sessionId, stt.sessionId);
      expect(texts(received), ['sentence 1', 'sentence 2']);
      expect(summary.reason, 'stopped');
      expect(summary.totalSeconds, closeTo(1.8, 1e-9));
      expect(summary.jobId, server.sttConns.single.jobId);
      expect(
          server.sttConns.single.audio.toBytes(), [...pcm(1.2), ...pcm(0.6)]);
    });

    test('partials and transcripts filter the events', () async {
      final stt = await open();
      final partials = stt.partials.toList();
      await stt.sendAudio(pcm(1));
      await stt.stop();
      expect((await partials).map((p) => p.tentative), ['part 1', 'part 2']);

      final other = await open();
      final transcripts = other.transcripts.toList();
      await other.sendAudio(pcm(1));
      await other.stop();
      expect((await transcripts).map((t) => t.text), ['sentence 1']);
    });

    test('takes no audio after stop', () async {
      final stt = await open();
      await stt.stop();
      await expectLater(
          stt.sendAudio(pcm(0.1)), throwsA(isA<SessionEndedException>()));
      await expectLater(
          stt.finishSentence(), throwsA(isA<SessionEndedException>()));
    });

    test('a dropped connection drains, then throws', () async {
      server.stt.actions.add(SttAction('abort', afterBytes: second));
      final stt = await open();
      final events = collect(stt.events);
      await stt.sendAudio(pcm(1));
      final (received, error) = await events;
      expect(error, isA<StreamConnectionLostException>());
      expect(partialsOf(received), isNotEmpty);
    });
  });

  group('transcribeLive', () {
    for (final partials in [true, false]) {
      test('yields transcripts per pause (partials: $partials)', () async {
        server.stt.autoCutSeconds = 1; // the speaker pauses every second
        final audio = pcm(2.5);
        final (events, error) = await collect(transcribeLive(
          optionsFor(server),
          chunked(audio),
          sampleRate: 16000,
          language: 'ar',
          partials: partials,
        ));
        expect(error, isNull);
        expect(texts(events), ['sentence 1', 'sentence 2', 'sentence 3']);
        expect(
          [for (final t in events.whereType<Transcript>()) t.index],
          [0, 1, 2],
        );
        expect(partialsOf(events), hasLength(partials ? 5 : 0));
        if (partials) {
          // A sentence's partials come before its transcript.
          expect(events.first, isA<PartialTranscript>());
          expect(
            events.indexWhere((e) => e is Transcript),
            greaterThan(events.indexWhere((e) => e is PartialTranscript)),
          );
        }
        final conn = server.sttConns.single;
        expect(conn.live, isTrue);
        expect(conn.audio.toBytes(), audio);
        // No terminology and no cuts: the server ends sentences itself.
        expect(conn.received.map((f) => f['type']), ['stop']);
        final saved = events.last as SessionSaved;
        expect(saved.jobId, conn.jobId);
      });
    }

    test('reconnects and replays the audio since the last transcript',
        () async {
      server.stt
        ..autoCutSeconds = 1
        ..actions.add(SttAction('abort', afterBytes: second + second ~/ 2));
      final audio = pcm(3);
      final (events, error) = await collect(transcribeLive(
        optionsFor(server),
        chunked(audio, delay: const Duration(milliseconds: 5)),
        sampleRate: 16000,
        language: 'ar',
        reconnect: fast,
      ));
      expect(error, isNull);
      final reconnected = events.whereType<Reconnected>().single;
      expect(reconnected.reason, 'connection_lost');
      expect(reconnected.attempt, 1);
      expect(reconnected.sessionId, server.sttConns[1].sessionId);
      expect(events.whereType<AudioDropped>(), isEmpty);
      expect(texts(events).first, 'sentence 1');
      final [first, replayed] = server.sttConns;
      expect(replayed.live, isTrue);
      expect(replayed.query, first.query);
      final sent = first.audio.toBytes();
      final rest = replayed.audio.toBytes();
      expect(sent.length, greaterThanOrEqualTo(second + second ~/ 2));
      // The second session starts after sentence 1 (already charged), and
      // no later than where the first connection dropped.
      expect(isSuffix(rest, audio), isTrue);
      expect(rest.length, lessThanOrEqualTo(audio.length - second));
      expect(rest.length, greaterThanOrEqualTo(audio.length - sent.length));
      expect(replayed.received.map((f) => f['type']), ['stop']);
    });

    test('rolls over before the session limit, losing nothing', () async {
      server.stt.maxSessionSeconds = 2;
      final options = optionsFor(
        server,
        rolloverMargin: const Duration(milliseconds: 1600),
        maxConnectAttempts: 1000,
      );
      final audio = pcm(2);
      final (events, error) = await collect(transcribeLive(
        options,
        chunked(audio, delay: const Duration(milliseconds: 40)),
        sampleRate: 16000,
        language: 'ar',
        reconnect: fast,
      ));
      expect(error, isNull);
      final rollovers = events.whereType<Reconnected>().toList();
      expect(rollovers, isNotEmpty);
      expect(rollovers.every((r) => r.reason == 'rollover'), isTrue);
      expect(server.sttConns, hasLength(rollovers.length + 1));
      expect(events.whereType<AudioDropped>(), isEmpty);
      // Nothing lost, nothing sent twice.
      final sent = BytesBuilder();
      for (final conn in server.sttConns) {
        sent.add(conn.audio.toBytes());
      }
      expect(sent.toBytes(), audio);
      await waitFor(() => server.sttConns.every((c) => c.closeCode != null));
      for (final conn in server.sttConns) {
        expect(conn.live, isTrue);
        expect(conn.received.map((f) => f['type']), ['stop']);
        expect(conn.closeCode, 1000);
      }
      final transcripts = events.whereType<Transcript>().toList();
      expect(
        transcripts.fold<double>(0, (sum, t) => sum + t.durationSeconds),
        closeTo(2, 1e-9),
      );
      expect([for (final t in transcripts) t.index],
          List.generate(transcripts.length, (i) => i));
    });

    test('never reconnects after a billing close', () async {
      server.stt
        ..autoCutSeconds = 1
        ..failAfterSegments = (1, 'insufficient_balance');
      final (events, error) = await collect(transcribeLive(
        optionsFor(server),
        chunked(pcm(3), delay: const Duration(milliseconds: 5)),
        sampleRate: 16000,
        language: 'ar',
        reconnect: fast,
      ));
      expect(error, isA<InsufficientBalanceException>());
      expect(texts(events), ['sentence 1']);
      expect(server.sttConns, hasLength(1));
    });

    test('invalid arguments fail before connecting', () {
      expect(
        () => transcribeLive(
          optionsFor(server),
          const Stream.empty(),
          sampleRate: 0,
        ),
        throwsArgumentError,
      );
      expect(server.attempts, isEmpty);
    });
  });

  test('speechToText.connectLive and transcribeLive', () async {
    final client = EchoNova(
      apiKey: 'ek_test',
      baseUrl: server.url.replace(scheme: 'http'),
    );
    addTearDown(client.close);
    final stt = await client.speechToText.connectLive(sampleRate: 16000);
    expect(stt.language, 'auto');
    await stt.stop();
    final events = await client.speechToText
        .transcribeLive(Stream.value(pcm(1)), sampleRate: 16000, language: 'en')
        .toList();
    expect(texts(events), ['sentence 1']);
    expect(partialsOf(events), isNotEmpty);
    final quiet = await client.speechToText
        .transcribeLive(Stream.value(pcm(1)),
            sampleRate: 16000, partials: false)
        .toList();
    expect(partialsOf(quiet), isEmpty);
    expect(server.attempts.map((a) => a.path), everyElement(sttLiveStreamPath));
    expect(server.attempts.first.headers['authorization'], 'Bearer ek_test');
    expect(server.sttConns[1].query, containsPair('language', 'en'));
    expect(server.sttConns[2].query, isNot(contains('language')));
  });
}
