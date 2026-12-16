import 'package:echonova_ai_flutter/echonova_ai_flutter.dart';
import 'package:echonova_ai_flutter/src/protocol/transcripts.dart';
import 'package:flutter_test/flutter_test.dart';

final _at = DateTime.utc(2026, 12, 17);

void main() {
  late TranscriptAssembler t;
  setUp(() => t = TranscriptAssembler());

  CallEvent? chunk(
    String stream,
    String segment,
    String text, {
    bool user = false,
  }) => t.onChunk(
    streamId: stream,
    segmentId: segment,
    fromUser: user,
    text: text,
    at: _at,
  );

  CallEvent? done(
    String stream,
    String segment, {
    bool user = false,
    bool isFinal = false,
  }) => t.onStreamDone(
    streamId: stream,
    segmentId: segment,
    fromUser: user,
    isFinal: isFinal,
    at: _at,
  );

  test('agent chunks add up and the end of the stream is final', () {
    expect((chunk('s1', 'g1', 'Hello') as AgentTranscript).text, 'Hello');
    final second = chunk('s1', 'g1', ' world') as AgentTranscript;
    expect(second.text, 'Hello world');
    expect(second.isFinal, isFalse);
    final last = done('s1', 'g1') as AgentTranscript;
    expect(last.text, 'Hello world');
    expect(last.isFinal, isTrue);
    expect(last.segmentId, 'g1');
  });

  test(
    'user updates replace the text; only a final stream ends the segment',
    () {
      expect(
        (chunk('u1', 'g1', 'how', user: true) as UserTranscript).text,
        'how',
      );
      expect(done('u1', 'g1', user: true), isNull);
      expect(
        (chunk('u2', 'g1', 'how are', user: true) as UserTranscript).text,
        'how are',
      );
      expect(done('u2', 'g1', user: true), isNull);
      expect(
        (chunk('u3', 'g1', 'how are you', user: true) as UserTranscript)
            .isFinal,
        isFalse,
      );
      final last =
          done('u3', 'g1', user: true, isFinal: true) as UserTranscript;
      expect(last.text, 'how are you');
      expect(last.isFinal, isTrue);
    },
  );

  test('empty chunks are skipped', () => expect(chunk('s1', 'g1', ''), isNull));

  test('the end of an unknown or replaced stream is ignored', () {
    expect(done('nope', 'g1'), isNull);
    chunk('u1', 'g1', 'a', user: true);
    chunk('u2', 'g1', 'ab', user: true);
    expect(done('u1', 'g1', user: true, isFinal: true), isNull);
  });

  test('user and agent segments with the same ID stay apart', () {
    chunk('s1', 'g1', 'agent');
    chunk('u1', 'g1', 'user', user: true);
    expect((done('s1', 'g1') as AgentTranscript).text, 'agent');
    expect(
      (done('u1', 'g1', user: true, isFinal: true) as UserTranscript).text,
      'user',
    );
  });

  test('a new segment drops the speaker\'s old partial', () {
    chunk('s1', 'g1', 'old');
    chunk('s2', 'g2', 'new');
    expect(done('s1', 'g1'), isNull);
    expect((done('s2', 'g2') as AgentTranscript).text, 'new');
  });

  test('final flag values', () {
    expect(parseFinalFlag('true'), isTrue);
    expect(parseFinalFlag('True'), isTrue);
    expect(parseFinalFlag('1'), isTrue);
    expect(parseFinalFlag('false'), isFalse);
    expect(parseFinalFlag(null), isFalse);
  });
}
