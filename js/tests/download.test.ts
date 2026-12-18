// Signed-link downloads: no credentials, streamed to disk or returned, expired links explained.
import { existsSync, mkdirSync, mkdtempSync, readdirSync, readFileSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { afterAll, describe, expect, it } from 'vitest';
import * as errors from '../src/errors.js';
import { EchoNova } from '../src/client.js';
import { caught, fail, JOB_ID, makeClient, ok, SIGNED_URL, TEST_KEY, type Captured, type Handler } from './rest-support.js';

const AUDIO = new Uint8Array(200_000).fill(1);
AUDIO.set(new TextEncoder().encode('RIFF'));
const root = mkdtempSync(join(tmpdir(), 'echonova-download-'));
afterAll(() => rmSync(root, { recursive: true, force: true }));
let n = 0;
const freshDir = (): string => {
  const dir = join(root, `d${(n += 1)}`);
  mkdirSync(dir);
  return dir;
};

/** The API answers job GETs; storage answers with `storage` replies in turn, then the audio. */
function routes(...storage: Array<Response | Error>): Handler {
  return (request: Captured) => {
    if (request.url.hostname === 'api.echonova.ai') {
      return ok({ id: JOB_ID, status: 'completed', audioUrl: SIGNED_URL, outputUrl: SIGNED_URL });
    }
    return storage.shift() ?? new Response(AUDIO, { status: 200 });
  };
}

const storageRequests = (requests: Captured[]) => requests.filter((r) => r.url.hostname === 'storage.example.com');

describe('client.download()', () => {
  it('sends no API key, default headers or auth hook headers to storage', async () => {
    const { client, requests } = makeClient(routes(), {
      defaultHeaders: { 'X-Team': 'a' },
      auth: () => ({ 'X-App': 'secret' }),
    });
    const data = await client.download(SIGNED_URL);
    expect(data).toEqual(AUDIO);
    const request = requests[0]!;
    expect(request.url.href).toBe(SIGNED_URL);
    expect(request.headers.has('authorization')).toBe(false);
    expect(request.headers.has('x-team')).toBe(false);
    expect(request.headers.has('x-app')).toBe(false);
    expect(request.headers.get('user-agent')).toMatch(/^echonova-js\//);
    expect(request.init.redirect).toBe('follow');
  });

  it('streams to a file and renames it into place', async () => {
    const dir = freshDir();
    const target = join(dir, 'speech.wav');
    const { client } = makeClient(routes());
    expect(await client.download(SIGNED_URL, { to: target })).toBe(target);
    expect(new Uint8Array(readFileSync(target))).toEqual(AUDIO);
    expect(readdirSync(dir)).toEqual(['speech.wav']); // no temporary file left
  });

  it('into a directory, keeps the link file name', async () => {
    const dir = freshDir();
    const { client } = makeClient(routes());
    expect(await client.download(SIGNED_URL, { to: dir })).toBe(join(dir, 'out.wav'));
  });

  it.each([
    ['..%2F..%2Fescaped.txt', 'escaped.txt'],
    ['%5C..%5Cx', 'x'],
    ['..%5C..%5Cwin.txt', 'win.txt'],
    ['%2e%2e', 'download'],
    ['.', 'download'],
    ['..%2F', 'download'],
    ['a%00b', 'download'],
    ['line%0Abreak', 'download'],
    ['.npmrc', 'download'],
    ['..%2F.env', 'download'],
  ])('into a directory, never leaves it (%s)', async (segment, expected) => {
    const dir = freshDir();
    const url = `https://storage.example.com/tts/${segment}?sv=2024&sig=REDACTED-secret-signature`;
    const { client } = makeClient(routes());
    expect(await client.download(url, { to: dir })).toBe(join(dir, expected));
    expect(readdirSync(dir)).toEqual([expected]);
    expect(readdirSync(join(dir, '..')).filter((f) => !/^d\d+$/.test(f))).toEqual([]);
  });

  it('an expired link is explained, hides the signature and leaves no file', async () => {
    const dir = freshDir();
    const { client, requests } = makeClient(routes(new Response('<Error><Code>AuthenticationFailed</Code></Error>', { status: 403 })));
    const error = (await caught(client.download(SIGNED_URL, { to: join(dir, 'x.wav') }))) as errors.DownloadExpiredError;
    expect(error).toBeInstanceOf(errors.DownloadExpiredError);
    expect(error.url).toBe('https://storage.example.com/tts/out.wav');
    expect(String(error)).not.toContain('sig=');
    expect(readdirSync(dir)).toEqual([]);
    expect(requests).toHaveLength(1);
  });

  it('retries transient storage errors', async () => {
    const { client, requests } = makeClient(routes(new Response('busy', { status: 503 }), new Response(null, { status: 500 })));
    expect(await client.download(SIGNED_URL)).toEqual(AUDIO);
    expect(requests).toHaveLength(3);
  });

  it('does not retry a missing file, and keeps no storage body', async () => {
    const body = `<Error>BlobNotFound ${SIGNED_URL}</Error>`;
    const { client, requests } = makeClient(routes(new Response(body, { status: 404 })));
    const error = (await caught(client.download(SIGNED_URL))) as errors.NotFoundError;
    expect(error).toBeInstanceOf(errors.NotFoundError);
    expect(error.rawBody).toBeNull();
    expect(String(error)).not.toContain('sig');
    expect(requests).toHaveLength(1);
  });

  it('restarts the file after a reset mid-download', async () => {
    const dir = freshDir();
    const target = join(dir, 'a.wav');
    const broken = new ReadableStream<Uint8Array>({
      start(controller) {
        controller.enqueue(new TextEncoder().encode('partial'));
        controller.error(Object.assign(new TypeError('terminated'), { cause: { code: 'ECONNRESET' } }));
      },
    });
    const { client, requests } = makeClient(routes(new Response(broken, { status: 200 })));
    await client.download(SIGNED_URL, { to: target });
    expect(new Uint8Array(readFileSync(target))).toEqual(AUDIO);
    expect(requests).toHaveLength(2);
  });

  it('gives up when no data arrives for the timeout', async () => {
    const stalled = () =>
      new Response(new ReadableStream<Uint8Array>({ start: (c) => c.enqueue(new Uint8Array([1])) }), { status: 200 });
    const { client, requests } = makeClient(routes(stalled(), stalled()), { maxRetries: 1 });
    const error = (await caught(client.download(SIGNED_URL, { timeout: 20 }))) as errors.APITimeoutError;
    expect(error).toBeInstanceOf(errors.APITimeoutError);
    expect(error.kind).toBe('read');
    expect(error.message).not.toContain('sig=');
    expect(requests).toHaveLength(2);
  });

  it('logs the link without its query string', async () => {
    const logs: string[] = [];
    const logger = { error: () => {}, warn: () => {}, info: (m: string) => void logs.push(m), debug: (m: string) => void logs.push(m) };
    const { client } = makeClient(routes(new Response(null, { status: 500 })), { logLevel: 'debug', logger });
    await client.download(SIGNED_URL);
    const text = logs.join('\n');
    expect(text).toContain('storage.example.com/tts/out.wav');
    expect(text).not.toContain('sig=');
    expect(text).not.toContain('REDACTED-secret');
  });

  it.each([null, undefined, '', 'ftp://example.com/a.wav', 'not a url'])('refuses %j', async (url) => {
    const { client, requests } = makeClient(routes());
    expect(await caught(client.download(url as string))).toBeInstanceOf(errors.UsageError);
    expect(requests).toHaveLength(0);
  });
});

describe('jobs.download()', () => {
  it('gets the job for a fresh link first', async () => {
    const dir = freshDir();
    const { client, requests } = makeClient(routes());
    const path = await client.textToSpeech.jobs.download(JOB_ID, { to: join(dir, 'job.wav') });
    expect(existsSync(path)).toBe(true);
    expect(requests.map((r) => `${r.method} ${r.url.hostname}${r.url.pathname}`)).toEqual([
      `GET api.echonova.ai/v1/text-to-speech/jobs/${JOB_ID}`,
      'GET storage.example.com/tts/out.wav',
    ]);
    expect(requests[0]!.headers.get('authorization')).toBe(`Bearer ${TEST_KEY}`);
    expect(storageRequests(requests)[0]!.headers.has('authorization')).toBe(false);
    expect(await client.soundCleaning.jobs.download({ id: JOB_ID })).toEqual(AUDIO);
  });

  it('explains an unfinished or failed job', async () => {
    const unfinished = makeClient(() => ok({ id: JOB_ID, status: 'processing' })).client;
    expect(await caught(unfinished.textToSpeech.jobs.download(JOB_ID))).toBeInstanceOf(errors.UsageError);
    expect(await caught(unfinished.soundCleaning.jobs.download(JOB_ID))).toBeInstanceOf(errors.UsageError);
    const failed = makeClient(() => ok({ id: JOB_ID, status: 'failed', error: 'bad audio' })).client;
    const error = (await caught(failed.textToSpeech.jobs.download(JOB_ID))) as errors.JobFailedError;
    expect(error).toBeInstanceOf(errors.JobFailedError);
    expect(error.message).toContain('bad audio');
  });

  it('a 404 from the API is not a storage error', async () => {
    const { client } = makeClient(() => fail(404, 'TTS Job not found'));
    expect(await caught(client.textToSpeech.jobs.download(JOB_ID))).toBeInstanceOf(errors.JobNotFoundError);
  });
});

describe('an existing file in a directory', () => {
  it('in a directory, is not replaced and nothing is sent', async () => {
    const dir = freshDir();
    writeFileSync(join(dir, 'out.wav'), 'keep me');
    const { client, requests } = makeClient(routes());
    const error = (await caught(client.download(SIGNED_URL, { to: dir }))) as errors.UsageError;
    expect(error).toBeInstanceOf(errors.UsageError);
    expect(error.message).toContain(join(dir, 'out.wav'));
    expect(error.message).toContain('overwrite: true');
    expect(readFileSync(join(dir, 'out.wav'), 'utf8')).toBe('keep me');
    expect(readdirSync(dir)).toEqual(['out.wav']);
    expect(requests).toHaveLength(0);
  });

  it('is not protected when you name the file path: it is replaced', async () => {
    const dir = freshDir();
    const target = join(dir, 'speech.wav');
    writeFileSync(target, 'old');
    const { client } = makeClient(routes());
    expect(await client.download(SIGNED_URL, { to: target })).toBe(target);
    expect(new Uint8Array(readFileSync(target))).toEqual(AUDIO);
    expect(readdirSync(dir)).toEqual(['speech.wav']);
  });

  it('is replaced with overwrite: true', async () => {
    const dir = freshDir();
    writeFileSync(join(dir, 'out.wav'), 'old');
    const { client } = makeClient(routes());
    expect(await client.download(SIGNED_URL, { to: dir, overwrite: true })).toBe(join(dir, 'out.wav'));
    expect(new Uint8Array(readFileSync(join(dir, 'out.wav')))).toEqual(AUDIO);
    expect(readdirSync(dir)).toEqual(['out.wav']);
  });

  it('that appears during the download is not replaced, and no temporary file is left', async () => {
    const dir = freshDir();
    const target = join(dir, 'out.wav');
    const { client } = makeClient(() => {
      writeFileSync(target, 'written meanwhile');
      return new Response(AUDIO, { status: 200 });
    });
    expect(await caught(client.download(SIGNED_URL, { to: dir }))).toBeInstanceOf(errors.UsageError);
    expect(readFileSync(target, 'utf8')).toBe('written meanwhile');
    expect(readdirSync(dir)).toEqual(['out.wav']);
  });

  it('jobs.download passes overwrite on', async () => {
    const dir = freshDir();
    const target = join(dir, 'out.wav'); // the link's file name
    writeFileSync(target, 'old');
    const { client } = makeClient(routes());
    expect(await caught(client.textToSpeech.jobs.download(JOB_ID, { to: dir }))).toBeInstanceOf(errors.UsageError);
    expect(await client.textToSpeech.jobs.download(JOB_ID, { to: dir, overwrite: true })).toBe(target);
    expect(await client.soundCleaning.jobs.download(JOB_ID, { to: dir, overwrite: true })).toBe(target);
  });
});

describe('limits', () => {
  /** An endless body of 1 KiB chunks, counting what the download pulls. */
  function endless() {
    const seen = { pulled: 0, cancelled: false };
    const body = new ReadableStream<Uint8Array>(
      {
        pull(controller) {
          seen.pulled += 1;
          controller.enqueue(new Uint8Array(1024).fill(1));
        },
        cancel() {
          seen.cancelled = true;
        },
      },
      { highWaterMark: 0 },
    );
    return { body, seen };
  }

  /** A body that sends one byte every `ms` milliseconds and never ends. */
  const trickle = (ms: number) =>
    new Response(
      new ReadableStream<Uint8Array>({
        async pull(controller) {
          await new Promise((resolve) => setTimeout(resolve, ms));
          controller.enqueue(new Uint8Array([1]));
        },
      }),
      { status: 200 },
    );

  it('defaults: 64 MiB in memory, 10 minutes per download', () => {
    const { client } = makeClient(routes());
    expect(client.maxResponseBytes).toBe(64 * 1024 * 1024);
    expect(client.downloadTimeout).toBe(600_000);
  });

  it('a download into memory past maxResponseBytes stops, is not retried, and says why', async () => {
    const { body, seen } = endless();
    const { client, requests } = makeClient(routes(new Response(body, { status: 200 })), { maxResponseBytes: 10_000 });
    const error = (await caught(client.download(SIGNED_URL))) as errors.ProtocolError;
    expect(error).toBeInstanceOf(errors.ProtocolError);
    expect(error.rule).toBe('response_too_large');
    expect(error.message).toContain('maxResponseBytes');
    expect(error.message).not.toContain('sig=');
    expect(seen.pulled).toBeLessThanOrEqual(11);
    expect(seen.cancelled).toBe(true);
    expect(requests).toHaveLength(1);
  });

  it('a declared Content-Length past maxResponseBytes is refused before reading', async () => {
    const { body, seen } = endless();
    const reply = new Response(body, { status: 200, headers: { 'Content-Length': String(1024 * 1024) } });
    const { client } = makeClient(routes(reply), { maxResponseBytes: 10_000 });
    expect(await caught(client.download(SIGNED_URL))).toBeInstanceOf(errors.ProtocolError);
    expect(seen.pulled).toBe(0);
  });

  it('a download to a file is not capped', async () => {
    const dir = freshDir();
    const { client } = makeClient(routes(), { maxResponseBytes: 1000 });
    const path = await client.download(SIGNED_URL, { to: join(dir, 'big.wav') });
    expect(new Uint8Array(readFileSync(path))).toEqual(AUDIO);
  });

  it('a download past downloadTimeout is a total timeout and leaves no file', async () => {
    const dir = freshDir();
    const { client, requests } = makeClient(routes(trickle(5), trickle(5)), { downloadTimeout: 100 });
    const error = (await caught(client.download(SIGNED_URL, { to: join(dir, 'slow.wav') }))) as errors.APITimeoutError;
    expect(error).toBeInstanceOf(errors.APITimeoutError);
    expect(error.kind).toBe('total');
    expect(error.message).toContain('downloadTimeout');
    expect(error.message).not.toContain('sig=');
    expect(readdirSync(dir)).toEqual([]);
    expect(requests).toHaveLength(1); // not retried past the deadline
  });

  it('does not wait for a retry that would pass downloadTimeout', async () => {
    const busy = new Response('busy', { status: 503, headers: { 'Retry-After': '30' } });
    const { client, requests, time } = makeClient(routes(busy), { downloadTimeout: 5_000 });
    const error = await caught(client.download(SIGNED_URL));
    expect(error).toBeInstanceOf(errors.ServiceUnavailableError);
    expect(storageRequests(requests)).toHaveLength(1);
    expect(time.sleeps).toEqual([]);
    // With room for the wait, the same answer is retried.
    const busyAgain = new Response('busy', { status: 503, headers: { 'Retry-After': '30' } });
    const roomy = makeClient(routes(busyAgain), { downloadTimeout: 60_000 });
    expect(await roomy.client.download(SIGNED_URL)).toEqual(AUDIO);
    expect(storageRequests(roomy.requests)).toHaveLength(2);
    expect(roomy.time.sleeps).toHaveLength(1);
  });

  it('downloadTimeout: null turns the deadline off', async () => {
    const { client } = makeClient(routes(), { downloadTimeout: null });
    expect(client.downloadTimeout).toBeNull();
    expect(await client.download(SIGNED_URL)).toEqual(AUDIO);
  });

  it.each([
    { maxResponseBytes: 0 },
    { maxResponseBytes: -1 },
    { maxResponseBytes: 1.5 },
    { maxResponseBytes: Number.POSITIVE_INFINITY },
    { downloadTimeout: 0 },
    { downloadTimeout: -5 },
    { downloadTimeout: Number.NaN },
  ])('checks %j', (options) => {
    expect(() => new EchoNova({ apiKey: TEST_KEY, ...options })).toThrow(errors.UsageError);
  });

  it('withOptions keeps and changes them', () => {
    const { client } = makeClient(routes(), { maxResponseBytes: 1000, downloadTimeout: 5000 });
    const copy = client.withOptions({ maxRetries: 0 });
    expect([copy.maxResponseBytes, copy.downloadTimeout]).toEqual([1000, 5000]);
    const changed = client.withOptions({ maxResponseBytes: 2000, downloadTimeout: null });
    expect([changed.maxResponseBytes, changed.downloadTimeout]).toEqual([2000, null]);
  });
});
