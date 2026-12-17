/** Live Speech to Text: SttLiveSession and transcribeLive against the mock server's live path. */

import { afterEach, beforeEach, describe, expect, it } from 'vitest';
import { InsufficientBalanceError, UsageError } from '../../src/errors.js';
import {
  STT_LIVE_PATH,
  connectSttLive,
  transcribeLive,
  type LiveSttEvent,
  type PartialTranscript,
  type Reconnected,
  type SttLiveSession,
  type StreamOptions,
  type TranscribeLiveEvent,
  type TranscribeLiveOptions,
  type Transcript,
} from '../../src/streaming/index.js';
import type { AudioSource } from '../../src/streaming/stt-session.js';
import { MockServer } from './mock-server.js';
import { concat, delay, optionsFor, pcm, waitFor } from './stream-helpers.js';

const FAST = { maxAttempts: 3, initialDelay: 10 };
const SENTENCE = 32_000; // bytes in one 1-second sentence at 16 kHz

let server: MockServer;

beforeEach(async () => {
  server = await new MockServer().start();
  server.stt.autoCutSeconds = 1; // a "pause" every second of audio
});

afterEach(async () => {
  await server.stop();
});

const open = (init: Partial<Parameters<typeof connectSttLive>[1]> = {}): Promise<SttLiveSession> =>
  connectSttLive(optionsFor(server), { sampleRate: 16_000, language: 'ar', ...init });

async function drain(stt: SttLiveSession): Promise<{ events: LiveSttEvent[]; error: unknown }> {
  const events: LiveSttEvent[] = [];
  try {
    for await (const event of stt) events.push(event);
  } catch (error) {
    return { events, error };
  }
  return { events, error: null };
}

async function* source(data: Uint8Array, chunk = 3_200, pause = 0): AsyncGenerator<Uint8Array> {
  for (let i = 0; i < data.length; i += chunk) {
    if (pause) await delay(pause);
    yield data.subarray(i, i + chunk);
  }
}

async function run(
  audio: AudioSource,
  init: Partial<TranscribeLiveOptions> = {},
  options: StreamOptions = optionsFor(server),
): Promise<{ events: TranscribeLiveEvent[]; error: unknown }> {
  const events: TranscribeLiveEvent[] = [];
  try {
    for await (const event of transcribeLive(options, audio, { sampleRate: 16_000, language: 'ar', ...init })) events.push(event);
  } catch (error) {
    return { events, error };
  }
  return { events, error: null };
}

const transcripts = (events: readonly { type: string }[]): Transcript[] =>
  events.filter((e): e is Transcript => e.type === 'transcript');
const partials = (events: readonly { type: string }[]): PartialTranscript[] =>
  events.filter((e): e is PartialTranscript => e.type === 'transcript.partial');
const reconnects = (events: TranscribeLiveEvent[]): Reconnected[] => events.filter((e): e is Reconnected => e.type === 'reconnected');
const sentAudio = (conn: number): Uint8Array => concat(server.sttConns[conn]!.audio);

describe('SttLiveSession', () => {
  it('opens the live path with the segment stream query', async () => {
    const stt = await open();
    try {
      expect(server.attempts[0]!.path).toBe(STT_LIVE_PATH);
      expect(STT_LIVE_PATH).toBe('/v1/speech-to-text/stream/live');
      expect(server.sttConns[0]!.query).toEqual({ sample_rate: '16000', language: 'ar', encoding: 'pcm_s16le' });
      expect([stt.sessionId, stt.jobId, stt.maxSessionSeconds]).toEqual([server.sttConns[0]!.sessionId, server.sttConns[0]!.jobId, 1500]);
      expect(String(stt)).toMatch(/^SttLiveSession\(/);
      expect('setTerminology' in stt).toBe(false);
      expect('endSegment' in stt).toBe(false);
    } finally {
      await stt.stop();
    }
  });

  it('yields partials while a sentence is spoken, then its final transcript', async () => {
    const stt = await open();
    await stt.sendAudio(pcm(1.6));
    const summary = await stt.stop();
    const { events, error } = await drain(stt);
    expect(error).toBeNull();
    expect(events.map((e) => e.type)).toEqual([
      'transcript.partial', // 0.5 s
      'transcript', // 1 s: the sentence ends
      'transcript.partial', // 1.5 s, the next sentence
      'transcript', // stop() finishes it
      'session.ended',
      'session.saved',
    ]);
    expect(partials(events)[0]).toMatchObject({ confirmed: 'segment 1', tentative: 'part 1', language: 'ar', audioSeconds: 0.5 });
    expect(partials(events)[0]!.sessionId).toBe(stt.sessionId);
    expect(transcripts(events).map((t) => [t.text, t.index])).toEqual([
      ['segment 1', 0],
      ['segment 2', 1],
    ]);
    expect(summary).toMatchObject({ reason: 'stopped', totalSeconds: 1.6, savedStatus: 'saved' });
  });

  it('finishSentence() sends end_segment after the buffered audio', async () => {
    server.stt.autoCutSeconds = 15;
    const stt = await open();
    await stt.sendAudio(pcm(0.03)); // under one 100 ms frame: still in the framer
    expect(server.sttConns[0]!.audio).toEqual([]);
    await stt.finishSentence();
    await waitFor(() => server.sttConns[0]!.received.length > 0);
    expect(server.sttConns[0]!.received).toEqual([{ type: 'end_segment' }]);
    expect(concat(server.sttConns[0]!.audio)).toEqual(pcm(0.03));
    await stt.sendAudio(pcm(0.2));
    await stt.finishSentence();
    await stt.stop();
    const { events } = await drain(stt);
    expect(transcripts(events).map((t) => t.text)).toEqual(['segment 1']); // 30 ms is too short for one
    expect(server.sttConns[0]!.received.map((f) => f['type'])).toEqual(['end_segment', 'end_segment', 'stop']);
  });

  it('drops a malformed partial and keeps going', async () => {
    server.stt.malformedPartial = true;
    const stt = await open();
    await stt.sendAudio(pcm(0.6));
    await stt.stop();
    const { events, error } = await drain(stt);
    expect(error).toBeNull();
    expect(partials(events).map((p) => p.confirmed)).toEqual(['segment 1']);
    expect(events.some((e) => e.type === 'unknown')).toBe(false);
  });

  it('transcripts() skips the partials', async () => {
    const stt = await open();
    const feeding = stt.feedFrom(pcm(1.2));
    const texts: string[] = [];
    for await (const t of stt.transcripts()) texts.push(t.text);
    expect((await feeding).reason).toBe('stopped');
    expect(texts).toEqual(['segment 1', 'segment 2']);
  });
});

describe('transcribeLive', () => {
  it('yields partials and final sentences, and lets the server find the pauses', async () => {
    const audio = pcm(2.5);
    const { events, error } = await run(source(audio));
    expect(error).toBeNull();
    expect(transcripts(events).map((t) => [t.text, t.index])).toEqual([
      ['segment 1', 0],
      ['segment 2', 1],
      ['segment 3', 2],
    ]);
    expect(partials(events).length).toBeGreaterThanOrEqual(3);
    expect(events.indexOf(partials(events)[0]!)).toBeLessThan(events.indexOf(transcripts(events)[0]!));
    expect(sentAudio(0)).toEqual(audio);
    expect(server.sttConns[0]!.received.map((f) => f['type'])).toEqual(['stop']); // no end_segment: the server cuts
    expect(server.attempts.map((a) => a.path)).toEqual([STT_LIVE_PATH]);
    expect(events.at(-1)).toMatchObject({ type: 'session.saved', status: 'saved' });
  });

  it('leaves partials out with partials: false', async () => {
    const { events, error } = await run(source(pcm(2.5)), { partials: false });
    expect(error).toBeNull();
    expect(partials(events)).toEqual([]);
    expect(transcripts(events)).toHaveLength(3);
  });

  it('reconnects after a drop and replays only the audio since the last final sentence', async () => {
    server.stt.actions.push({ kind: 'abort', after: SENTENCE + 16_000 }); // half-way through sentence 2
    const audio = pcm(3);
    const { events, error } = await run(source(audio, 3_200, 5), { reconnect: FAST });
    expect(error).toBeNull();
    expect(reconnects(events).map((r) => [r.reason, r.attempt])).toEqual([['connection_lost', 1]]);
    expect(transcripts(events)[0]!.text).toBe('segment 1');
    const replayed = sentAudio(1);
    const from = audio.length - replayed.length;
    expect(from).toBeGreaterThanOrEqual(SENTENCE); // sentence 1 is final: never sent twice
    expect(from).toBeLessThanOrEqual(SENTENCE + 16_000);
    expect(replayed).toEqual(audio.subarray(from));
    expect(server.attempts.every((a) => a.path === STT_LIVE_PATH)).toBe(true);
    expect(events.some((e) => e.type === 'audio.dropped')).toBe(false);
  });

  it('rolls over before the session limit', async () => {
    server.stt.maxSessionSeconds = 2;
    server.stt.autoCutSeconds = 15;
    const audio = pcm(2);
    const { events, error } = await run(
      source(audio, 3_200, 40),
      { reconnect: FAST },
      optionsFor(server, { rolloverMargin: 1_600, maxConnectAttempts: 1_000 }),
    );
    expect(error).toBeNull();
    const rollovers = reconnects(events);
    expect(rollovers.length).toBeGreaterThan(0);
    expect(rollovers.every((r) => r.reason === 'rollover' && r.attempt === 0)).toBe(true);
    expect(server.sttConns).toHaveLength(rollovers.length + 1);
    expect(concat(server.sttConns.map((c) => concat(c.audio)))).toEqual(audio); // nothing lost, nothing sent twice
    await waitFor(() => server.sttConns.every((c) => c.closeCode !== null));
    for (const conn of server.sttConns) expect(conn.received.map((f) => f['type'])).toEqual(['stop']);
    expect(transcripts(events).reduce((n, t) => n + t.durationSeconds, 0)).toBeCloseTo(2);
  });

  it('never reconnects after a billing close', async () => {
    server.stt.failAfterSegments = [1, 'insufficient_balance'];
    const { events, error } = await run(source(pcm(3), 3_200, 5), { reconnect: FAST });
    expect(error).toBeInstanceOf(InsufficientBalanceError);
    expect(transcripts(events).map((t) => t.text)).toEqual(['segment 1']);
    expect(server.sttConns).toHaveLength(1);
  });

  it('checks its arguments before connecting', () => {
    const init = { sampleRate: 16_000, language: 'ar' } as const;
    expect(() => transcribeLive(optionsFor(server), new Uint8Array(0), { ...init, sampleRate: 16_000.5 })).toThrow(UsageError);
    expect(() => transcribeLive(optionsFor(server), new Uint8Array(0), { ...init, terminology: { keywords: ['x'] } } as never)).toThrow(
      /terminology/,
    );
    expect(() => transcribeLive(optionsFor(server), new Uint8Array(0), { ...init, segmentSeconds: 5 } as never)).toThrow(/segmentSeconds/);
    expect(server.attempts).toEqual([]);
  });
});
