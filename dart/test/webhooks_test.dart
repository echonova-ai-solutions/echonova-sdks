import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:echonova_ai/echonova_ai.dart';
import 'package:test/test.dart';

import 'support/spec.dart';

final vectors = maps(loadSpecMap('fixtures/webhooks/vectors.json')['vectors']);

Map<String, Object?> vector(String name) =>
    vectors.firstWhere((v) => v['name'] == name);

Map<String, String> headersOf(Map<String, Object?> v) =>
    (v['headers']! as Map).cast<String, String>();

List<String> secretsOf(Map<String, Object?> v) =>
    (v['secrets']! as List<Object?>).cast<String>();

DateTime nowOf(Map<String, Object?> v) =>
    DateTime.fromMillisecondsSinceEpoch((v['now']! as int) * 1000, isUtc: true);

List<int> bodyOf(Map<String, Object?> v) => utf8.encode(v['body']! as String);

WebhookEvent verifyVector(Map<String, Object?> v) => verifyWebhook(
      bodyOf(v),
      headersOf(v),
      secretsOf(v),
      tolerance: Duration(seconds: v['tolerance_seconds']! as int),
      now: nowOf(v),
    );

const testSecret = 'whsec_TEST0000000000000000000000000000000000000000';
const testWebhookId = 'msg_1';

/// Signs [body] like EchoNova does (Standard Webhooks v1).
Map<String, String> signed(String event, String body,
    {String timestamp = '1000'}) {
  final key = base64.decode(testSecret.substring('whsec_'.length));
  final message = utf8.encode('$testWebhookId.${timestamp.trim()}.$body');
  final signature = base64.encode(Hmac(sha256, key).convert(message).bytes);
  return {
    'X-Webhook-Event': event,
    'webhook-id': testWebhookId,
    'webhook-timestamp': timestamp,
    'webhook-signature': 'v1,$signature',
  };
}

WebhookEvent verifySigned(String event, Object payload) {
  final body = jsonEncode(payload);
  return verifyWebhook(
    utf8.encode(body),
    signed(event, body),
    [testSecret],
    now: DateTime.fromMillisecondsSinceEpoch(1000 * 1000),
  );
}

String typeName(WebhookEvent event) => switch (event) {
      JobCompleted() => 'JobCompleted',
      AgentSessionEnded() => 'AgentSessionEnded',
      AgentTranscriptReady() => 'AgentTranscriptReady',
      WebhookTest() => 'WebhookTest',
      JobFailed() => 'JobFailed',
      SpendingWarning() => 'SpendingWarning',
      SpendingExhausted() => 'SpendingExhausted',
      UnknownWebhookEvent() => 'UnknownEvent',
    };

void main() {
  group('shared vectors', () {
    for (final v in vectors) {
      test('${v['name']}', () {
        if (v['expect'] == 'valid') {
          final event = verifyVector(v);
          expect(typeName(event), v['expect_type']);
          expect(event.webhookId, v['expect_webhook_id']);
          expect(event.dedupeKey, v['expect_webhook_id']);
          if (v.containsKey('expect_transcript_ids')) {
            final ready = event as AgentTranscriptReady;
            expect(ready.transcript?.map((m) => m.id).toList(),
                v['expect_transcript_ids']);
          }
        } else {
          expect(
            () => verifyVector(v),
            throwsA(isA<WebhookVerificationException>()
                .having((e) => e.reason.name, 'reason', v['reason'])),
          );
        }
      });
    }
  });

  test('parsed fields and dedupe key', () {
    final v = vector('tts job.completed');
    final event = verifyWebhook(bodyOf(v), headersOf(v), [secretsOf(v).first],
        now: nowOf(v)) as JobCompleted;
    expect(event.service, 'tts');
    expect(event.text, 'مرحبا بكم في إيكونوڤا');
    expect(event.durationSeconds, 3.4);
    expect(event.dedupeKey, headersOf(v)['webhook-id']);
    expect(event.raw['audioUrl'], startsWith('https://'));
    expect(event.timestamp, 1762300800);
    expect(event.event, 'job.completed');
  });

  test('stt job.completed carries the transcript and terminology', () {
    final event = verifyVector(vector('stt job.completed with terminology'))
        as JobCompleted;
    expect(event.service, 'stt');
    expect(event.transcription, 'hello from the KYC team');
    expect(event.terminology, isA<Map<String, Object?>>());
    expect(event.audioUrl, isNull);
  });

  group('a job.completed without its result fails as a payload problem', () {
    for (final (name, body) in [
      ('tts without audioUrl', {'jobId': 'j', 'service': 'tts'}),
      (
        'tts with an empty audioUrl',
        {'jobId': 'j', 'service': 'tts', 'audioUrl': ''}
      ),
      (
        'tts with a non-string audioUrl',
        {'jobId': 'j', 'service': 'tts', 'audioUrl': 1}
      ),
      (
        'tts with only a transcription',
        {'jobId': 'j', 'service': 'tts', 'transcription': 'hi'}
      ),
      ('stt without transcription', {'jobId': 'j', 'service': 'stt'}),
      (
        'stt with a non-string transcription',
        {'jobId': 'j', 'service': 'stt', 'transcription': 1}
      ),
      (
        'stt with a null transcription',
        {'jobId': 'j', 'service': 'stt', 'transcription': null}
      ),
      (
        'stt with only an audioUrl',
        {'jobId': 'j', 'service': 'stt', 'audioUrl': 'https://x'}
      ),
    ]) {
      test(name, () {
        expect(
          () => verifySigned('job.completed', body),
          throwsA(isA<WebhookVerificationException>()
              .having((e) => e.reason, 'reason', WebhookFailure.payload)
              .having((e) => e.message, 'message', contains('missing'))),
        );
      });
    }
  });

  test('a job.completed for another service needs no particular result', () {
    final event = verifySigned('job.completed', {'jobId': 'j', 'service': 'x'})
        as JobCompleted;
    expect(event.service, 'x');
  });

  test('spending fields', () {
    final event = verifyVector(vector('spending.warning')) as SpendingWarning;
    expect(event.percentageUsed, 80);
    expect([event.creditsUsed, event.creditLimit], [8000, 10000]);
  });

  test('spending amounts are read from numbers and numeric strings', () {
    final event = verifySigned('spending.exhausted',
        {'apiKeyId': 'k', 'creditsUsed': 8000.5, 'creditLimit': '25'});
    expect(event, isA<SpendingExhausted>());
    event as SpendingExhausted;
    expect([event.creditsUsed, event.creditLimit], [8000.5, 25]);
    expect(event.dedupeKey, testWebhookId);
  });

  test('a spending event without its credits fails as a payload problem', () {
    for (final body in [
      {'apiKeyId': 'k', 'creditLimit': 10},
      {'apiKeyId': 'k', 'creditsUsed': 'lots', 'creditLimit': 10},
      {'apiKeyId': 'k', 'creditsUsed': 1, 'creditLimit': null},
    ]) {
      expect(
        () => verifySigned('spending.exhausted', body),
        throwsA(isA<WebhookVerificationException>()
            .having((e) => e.reason, 'reason', WebhookFailure.payload)),
      );
    }
  });

  test('percentages round half to even, like Python', () {
    int? percentage(Object value) => (verifySigned('spending.warning', {
          'apiKeyId': 'k',
          'creditsUsed': 1,
          'creditLimit': 2,
          'percentageUsed': value,
        }) as SpendingWarning)
            .percentageUsed;
    expect(percentage(80.5), 80);
    expect(percentage(81.5), 82);
    expect(percentage(79.6), 80);
    expect(percentage('90'), 90);
  });

  test('unknown events and non-object bodies parse as UnknownWebhookEvent', () {
    final event = verifySigned('job.completed', [1, 2]);
    expect(event, isA<UnknownWebhookEvent>());
    expect(event.raw, [1, 2]);
    expect(event.dedupeKey, testWebhookId);
  });

  test('a known event without its id fails as a payload problem', () {
    expect(
      () => verifySigned('job.failed', {'service': 'tts'}),
      throwsA(isA<WebhookVerificationException>()
          .having((e) => e.reason, 'reason', WebhookFailure.payload)),
    );
  });

  test('a signed body that is not JSON fails as a payload problem', () {
    const body = 'not json';
    expect(
      () => verifyWebhook(
          utf8.encode(body), signed('job.failed', body), [testSecret],
          now: DateTime.fromMillisecondsSinceEpoch(1000 * 1000)),
      throwsA(isA<WebhookVerificationException>()
          .having((e) => e.reason, 'reason', WebhookFailure.payload)),
    );
  });

  test('headers are case-insensitive and string bodies work via utf8', () {
    final v = vector('job.failed');
    final lowered = {
      for (final MapEntry(:key, :value) in headersOf(v).entries)
        key.toLowerCase(): value,
    };
    final event = verifyWebhook(bodyOf(v), lowered, secretsOf(v), now: nowOf(v))
        as JobFailed;
    expect(event.error, 'Transcription failed. Try again.');
  });

  test('non-ASCII digits in the timestamp are rejected', () {
    final v = vector('job.failed');
    final headers = {...headersOf(v), 'webhook-timestamp': '١٧٦٢٣٠٠٨٠٠'};
    expect(
      () => verifyWebhook(bodyOf(v), headers, secretsOf(v), now: nowOf(v)),
      throwsA(isA<WebhookVerificationException>()
          .having((e) => e.reason, 'reason', WebhookFailure.timestamp)),
    );
  });

  test('an absurdly large timestamp is out of tolerance', () {
    final v = vector('job.failed');
    final headers = {...headersOf(v), 'webhook-timestamp': '9' * 40};
    expect(
      () => verifyWebhook(bodyOf(v), headers, secretsOf(v), now: nowOf(v)),
      throwsA(isA<WebhookVerificationException>()
          .having((e) => e.reason, 'reason', WebhookFailure.timestamp)),
    );
  });

  test('a timestamp header longer than 15 characters is refused', () {
    // Signed correctly, so only the length can be the reason.
    WebhookEvent verifyAt(String timestamp) {
      const body = '{"jobId":"j","service":"tts","error":"x"}';
      return verifyWebhook(
        utf8.encode(body),
        signed('job.failed', body, timestamp: timestamp),
        [testSecret],
        now: DateTime.fromMillisecondsSinceEpoch(1000 * 1000),
      );
    }

    expect(verifyAt('${'0' * 11}1000').timestamp, 1000); // 15 characters
    expect(verifyAt('  ${'0' * 11}1000\t').timestamp, 1000); // trimmed
    expect(
      () => verifyAt('${'0' * 12}1000'), // 16 characters
      throwsA(isA<WebhookVerificationException>()
          .having((e) => e.reason, 'reason', WebhookFailure.timestamp)),
    );
  });

  test('an empty header counts as missing', () {
    final v = vector('job.failed');
    final headers = {...headersOf(v), 'webhook-signature': ''};
    expect(
      () => verifyWebhook(bodyOf(v), headers, secretsOf(v), now: nowOf(v)),
      throwsA(isA<WebhookVerificationException>()
          .having((e) => e.reason, 'reason', WebhookFailure.headers)),
    );
  });

  for (final secrets in [
    <String>[],
    <String>[''],
    <String>['whsec_'],
    <String>['whsec_not base64!'],
    <String>['whsec_TEST0000', 'whsec_%%%'],
  ]) {
    test('secrets $secrets is a programming error', () {
      final v = vector('job.failed');
      expect(
        () => verifyWebhook(bodyOf(v), headersOf(v), secrets, now: nowOf(v)),
        throwsA(isA<ArgumentError>()
            .having((e) => e.message, 'message', contains('secret'))),
      );
    });
  }

  for (final event in [
    'job.completed',
    'job.failed',
    'spending.warning',
    'spending.exhausted',
  ]) {
    test('a $event whose body names another event is refused', () {
      expect(
        () => verifySigned(event, {
          'type': 'agent.created',
          'jobId': 'j',
          'service': 'clean',
          'apiKeyId': 'k',
          'creditsUsed': 1,
          'creditLimit': 2,
        }),
        throwsA(isA<WebhookVerificationException>()
            .having((e) => e.reason, 'reason', WebhookFailure.payload)
            .having((e) => e.message, 'message',
                'webhook payload is not a $event event')),
      );
    });
  }
}
