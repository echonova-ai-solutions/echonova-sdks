import { createHmac } from 'node:crypto';
import { describe, expect, expectTypeOf, it, vi } from 'vitest';
import { WebhookVerificationError } from '../src/errors.js';
import { verifyWebhook, type JobCompleted, type UnknownEvent, type WebhookEvent } from '../src/webhooks.js';
import { loadSpec } from './helpers.js';

interface Vector {
  name: string;
  secrets: string[];
  now: number;
  tolerance_seconds: number;
  headers: Record<string, string>;
  body: string;
  expect: 'valid' | 'invalid';
  expect_type?: string;
  expect_webhook_id?: string;
  reason?: string;
  expect_transcript_ids?: string[] | null;
}

const VECTORS = loadSpec<{ vectors: Vector[] }>('fixtures/webhooks/vectors.json').vectors;
const vector = (name: string): Vector => {
  const found = VECTORS.find((v) => v.name === name);
  if (!found) throw new Error(`no vector ${name}`);
  return found;
};

const TYPE_NAMES: Record<WebhookEvent['type'], string> = {
  'job.completed': 'JobCompleted',
  'job.failed': 'JobFailed',
  'spending.warning': 'SpendingWarning',
  'spending.exhausted': 'SpendingExhausted',
  'session.ended': 'AgentSessionEnded',
  'session.transcript_ready': 'AgentTranscriptReady',
  'webhook.test': 'WebhookTest',
  unknown: 'UnknownEvent',
};

async function rejection(promise: Promise<unknown>): Promise<WebhookVerificationError> {
  const error = await promise.then(
    () => {
      throw new Error('expected verification to fail');
    },
    (e: unknown) => e,
  );
  expect(error).toBeInstanceOf(WebhookVerificationError);
  return error as WebhookVerificationError;
}

const SECRET = 'whsec_TEST0000000000000000000000000000000000000000';
const WEBHOOK_ID = 'msg_1';
function signed(body: string, event: string, timestamp = 1762300800): Record<string, string> {
  const key = Buffer.from(SECRET.slice('whsec_'.length), 'base64');
  const signature = createHmac('sha256', key).update(`${WEBHOOK_ID}.${timestamp}.${body}`).digest('base64');
  return {
    'X-Webhook-Event': event,
    'webhook-id': WEBHOOK_ID,
    'webhook-timestamp': String(timestamp),
    'webhook-signature': `v1,${signature}`,
  };
}

describe('shared webhook vectors', () => {
  it.each(VECTORS.map((v) => [v.name, v] as const))('%s', async (_name, v) => {
    const body = new TextEncoder().encode(v.body);
    const options = { toleranceSeconds: v.tolerance_seconds, now: v.now };
    if (v.expect === 'valid') {
      const event = await verifyWebhook(body, v.headers, v.secrets, options);
      expect(TYPE_NAMES[event.type]).toBe(v.expect_type);
      expect(event.webhookId).toBe(v.expect_webhook_id);
      expect(event.dedupeKey).toBe(v.expect_webhook_id);
      if ('expect_transcript_ids' in v) {
        if (event.type !== 'session.transcript_ready') throw new Error('wrong type');
        expect(event.transcript?.map((m) => m.id) ?? null).toEqual(v.expect_transcript_ids);
      }
    } else {
      const error = await rejection(verifyWebhook(body, v.headers, v.secrets, options));
      expect(error.reason).toBe(v.reason);
    }
  });
});

describe('verifyWebhook', () => {
  it('parses fields and the dedupe key', async () => {
    const v = vector('tts job.completed');
    const event = await verifyWebhook(v.body, v.headers, v.secrets[0]!, { now: v.now });
    expect(event.type).toBe('job.completed');
    if (event.type !== 'job.completed') return;
    expectTypeOf(event).toEqualTypeOf<JobCompleted>();
    expect(event.service).toBe('tts');
    expect(event.text).toBe('مرحبا بكم في إيكونوڤا');
    expect(event.durationSeconds).toBe(3.4);
    expect(event.dedupeKey).toBe(v.headers['webhook-id']);
    expect(String(event.raw['audioUrl']).startsWith('https://')).toBe(true);
    expect(event.timestamp).toBe(1762300800);
    expect(Object.isFrozen(event)).toBe(true);
  });

  it('parses STT terminology', async () => {
    const v = vector('stt job.completed with terminology');
    const event = await verifyWebhook(v.body, v.headers, v.secrets, { now: v.now });
    if (event.type !== 'job.completed') throw new Error('wrong type');
    expect(event.service).toBe('stt');
    expect(event.transcription).toBe('hello from the KYC team');
    expect(event.terminology).not.toBeNull();
    expect(event.audioUrl).toBeNull();
  });

  it('parses spending fields', async () => {
    const v = vector('spending.warning');
    const event = await verifyWebhook(v.body, v.headers, v.secrets, { now: v.now });
    if (event.type !== 'spending.warning') throw new Error('wrong type');
    expect(event.percentageUsed).toBe(80);
    expect(event.apiKeyName).toBe('production');
    expect([event.creditsUsed, event.creditLimit]).toEqual([8000, 10000]);
  });

  it('deduplicates unknown events by webhook-id too', async () => {
    const v = vector('unknown event name parses');
    const event = await verifyWebhook(v.body, v.headers, v.secrets, { now: v.now });
    expect(event).toMatchObject({ type: 'unknown', event: 'agent.created', dedupeKey: v.headers['webhook-id'] });
    if (event.type === 'unknown') expectTypeOf(event).toEqualTypeOf<UnknownEvent>();
  });

  it('reads headers case-insensitively and accepts string bodies', async () => {
    const v = vector('job.failed');
    const lowered = Object.fromEntries(Object.entries(v.headers).map(([k, val]) => [k.toLowerCase(), val]));
    const event = await verifyWebhook(v.body, lowered, v.secrets, { now: v.now });
    if (event.type !== 'job.failed') throw new Error('wrong type');
    expect(event.error).toBe('Transcription failed. Try again.');
  });

  it('accepts Headers, ArrayBuffer, Buffer and a Date for now', async () => {
    const v = vector('job.failed');
    const bytes = new TextEncoder().encode(v.body);
    const now = new Date(v.now * 1000);
    await expect(verifyWebhook(bytes.buffer as ArrayBuffer, new Headers(v.headers), v.secrets, { now })).resolves.toMatchObject({
      type: 'job.failed',
    });
    await expect(verifyWebhook(Buffer.from(v.body), v.headers, v.secrets, { now })).resolves.toMatchObject({
      type: 'job.failed',
    });
  });

  it('rejects non-ASCII digits in the timestamp', async () => {
    const v = vector('job.failed');
    const headers = { ...v.headers, 'webhook-timestamp': '١٧٦٢٣٠٠٨٠٠' };
    expect((await rejection(verifyWebhook(v.body, headers, v.secrets, { now: v.now }))).reason).toBe('timestamp');
  });

  it('rejects an empty header as missing', async () => {
    const v = vector('job.failed');
    const headers = { ...v.headers, 'webhook-signature': '' };
    expect((await rejection(verifyWebhook(v.body, headers, v.secrets, { now: v.now }))).reason).toBe('headers');
  });

  it('uses the current time by default', async () => {
    const v = vector('job.failed'); // signed in 2025: stale now
    expect((await rejection(verifyWebhook(v.body, v.headers, v.secrets))).reason).toBe('timestamp');
  });

  it.each([[''], [[]], [['']], [[5]], ['whsec_'], ['whsec_not base64!'], [['whsec_TEST0000', 'whsec_%%%']]] as const)(
    'treats an empty or malformed secret as a programming error (%j)',
    async (secret) => {
      const v = vector('job.failed');
      await expect(verifyWebhook(v.body, v.headers, secret as never, { now: v.now })).rejects.toThrow(TypeError);
      await expect(verifyWebhook(v.body, v.headers, secret as never, { now: v.now })).rejects.toThrow(/secret/);
    },
  );

  it('rejects a signed body that is not JSON', async () => {
    const body = 'not json';
    const error = await rejection(verifyWebhook(body, signed(body, 'job.failed'), SECRET, { now: 1762300800 }));
    expect(error.reason).toBe('payload');
  });

  it('rejects a known event missing a required field', async () => {
    const body = '{"service":"tts"}';
    const error = await rejection(verifyWebhook(body, signed(body, 'job.completed'), SECRET, { now: 1762300800 }));
    expect(error.reason).toBe('payload');
    expect(error.message).toMatch(/jobId/);
  });

  it.each([
    ['tts', '{"jobId":"j1","service":"tts","error":"failed"}', /audioUrl/],
    ['tts', '{"jobId":"j1","service":"tts","audioUrl":""}', /audioUrl/],
    ['tts', '{"jobId":"j1","service":"tts","audioUrl":42}', /audioUrl/],
    ['stt', '{"jobId":"j1","service":"stt","error":"failed"}', /transcription/],
    ['stt', '{"jobId":"j1","service":"stt","transcription":null}', /transcription/],
  ] as const)('rejects a %s job.completed without its result (%s)', async (_service, body, field) => {
    const error = await rejection(verifyWebhook(body, signed(body, 'job.completed'), SECRET, { now: 1762300800 }));
    expect(error.reason).toBe('payload');
    expect(error.message).toMatch(field);
  });

  it('does not require a result field for a service it does not know', async () => {
    const body = '{"jobId":"j1","service":"clean"}';
    const event = await verifyWebhook(body, signed(body, 'job.completed'), SECRET, { now: 1762300800 });
    expect(event).toMatchObject({ type: 'job.completed', service: 'clean', audioUrl: null, transcription: null });
  });

  it('rejects a timestamp longer than 15 characters before parsing it', async () => {
    const v = vector('job.failed');
    const padded = { ...v.headers, 'webhook-timestamp': `0${v.headers['webhook-timestamp']!.padStart(15, '0')}` };
    expect((await rejection(verifyWebhook(v.body, padded, v.secrets, { now: v.now }))).reason).toBe('timestamp');
    const spaced = { ...v.headers, 'webhook-timestamp': `  ${v.headers['webhook-timestamp']!}  ` };
    await expect(verifyWebhook(v.body, spaced, v.secrets, { now: v.now })).resolves.toMatchObject({ type: 'job.failed' });
  });

  it('parses a non-object payload as an unknown event', async () => {
    const body = '[1,2]';
    const event = await verifyWebhook(body, signed(body, 'job.completed'), SECRET, { now: 1762300800 });
    expect(event).toMatchObject({ type: 'unknown', event: 'job.completed', raw: [1, 2] });
  });

  it('refuses more than 10 signatures before computing any HMAC', async () => {
    const v = vector('11 signatures are refused even when one matches');
    const importKey = vi.spyOn(globalThis.crypto.subtle, 'importKey');
    const verify = vi.spyOn(globalThis.crypto.subtle, 'verify');
    try {
      const error = await rejection(verifyWebhook(v.body, v.headers, v.secrets, { now: v.now }));
      expect(error.reason).toBe('signature');
      expect(importKey).not.toHaveBeenCalled();
      expect(verify).not.toHaveBeenCalled();
    } finally {
      importKey.mockRestore();
      verify.mockRestore();
    }
  });

  it.each(['job.completed', 'job.failed', 'spending.warning', 'spending.exhausted'])(
    'refuses a %s whose body names another event',
    async (event) => {
      const body = JSON.stringify({
        type: 'agent.created',
        jobId: 'j1',
        service: 'clean',
        apiKeyId: 'k1',
        creditsUsed: 1,
        creditLimit: 2,
      });
      const error = await rejection(verifyWebhook(body, signed(body, event), SECRET, { now: 1762300800 }));
      expect(error.reason).toBe('payload');
      expect(error.message).toBe(`webhook payload is not a ${event} event`);
    },
  );

  it('rounds percentageUsed half to even and reads numeric strings', async () => {
    const body = '{"apiKeyId":"k1","creditsUsed":"8050.5","creditLimit":10000,"percentageUsed":80.5}';
    const event = await verifyWebhook(body, signed(body, 'spending.warning'), SECRET, { now: 1762300800 });
    if (event.type !== 'spending.warning') throw new Error('wrong type');
    expect(event.percentageUsed).toBe(80);
    expect(event.creditsUsed).toBe(8050.5);
    expect(event.dedupeKey).toBe(WEBHOOK_ID);
  });
});
