# EchoNova JavaScript and TypeScript SDK

Official JavaScript and TypeScript SDK for the [EchoNova API](https://echonova.ai/docs/developers): Text to Speech, Speech to Text and Sound Cleaning, plus agents (create and manage them, start live sessions) and website widget tickets.

> **Status: early release.** Before `1.0.0`, a new version may still change the interface. The [changelog](https://github.com/echonova-ai-solutions/echonova-sdks/releases) lists what changed.

- Typed results that mirror the API's JSON, with the request ID on every result.
- Retries that never charge you twice, client-side rate limiting, job polling and safe downloads.
- No runtime dependencies for REST: it uses the platform's `fetch`, `FormData` and `Blob`.

## Requirements

| Runtime | REST | Streaming | File paths |
|---|---|---|---|
| Node.js 22 or later, Bun, Deno 2 | yes | yes | yes |
| Cloudflare Workers | yes | yes, through a `fetch()` upgrade | only with the `nodejs_compat` flag, for files in the Worker's own `/tmp` |
| Vercel Edge | yes | no | no |
| Browsers | [proxy mode](#proxy-mode-and-browsers) | proxy mode | no |

Without file paths, pass a `Blob`, bytes or a stream, and download to memory. A stream refused at the handshake (401, 402, 429...) raises the same error as REST everywhere except in browsers, which don't say why.

## Install

```bash
npm install @echonova/ai
```

## Quick start

```ts
import EchoNova from '@echonova/ai';

const client = new EchoNova(); // reads ECHONOVA_API_KEY

const voices = await client.textToSpeech.voices.list(); // changes rarely: cache it
const voice = voices.items.find((v) => v.language === 'ar')!;

const speech = await client.textToSpeech.generate({ text: 'أهلاً بك في إيكونوڤا', voiceId: voice.id });
console.log(speech.durationSeconds, speech.creditsConsumed, speech.requestId);
await client.download(speech.audioUrl, { to: 'speech.wav' });
```

CommonJS works too: `const { EchoNova } = require('@echonova/ai');`.

Create one client and reuse it: it keeps the rate-limit state that all calls share. `await client.close()` cancels calls still in flight and refuses new ones; `await using client = new EchoNova()` closes it at the end of the scope.

The examples use `await using`, which needs TypeScript 5.2 or later, or Node.js 24 or later in plain JavaScript. On Node.js 22 without TypeScript, call `await client.close()` (or the stream's `close()`) in a `finally` block instead.

## Configuration

| Option | Default | |
|---|---|---|
| `apiKey` | `ECHONOVA_API_KEY` | Surrounding whitespace is removed. |
| `baseURL` | `ECHONOVA_BASE_URL`, else `https://api.echonova.ai` | The host only: request paths already start with `/v1`. |
| `auth` | none | A function returning headers, called before every request ([proxy mode](#proxy-mode-and-browsers)). |
| `timeout` | per operation | Milliseconds for one attempt. |
| `maxRetries` | `2` | |
| `deadline` | none | Total milliseconds for one call, retries and rate-limit waits included. |
| `rateLimitPreflight` | `true` | Wait for the rate-limit window instead of sending a request that would be refused. |
| `defaultHeaders` | none | Sent with every API request. A `null` value removes a header. |
| `fetch` | `globalThis.fetch` | Your own `fetch` (proxies, instrumentation). |
| `onRequest`, `onResponse` | none | Called for each attempt of an API call (not downloads). `onRequest` may add headers. |
| `logLevel`, `logger` | `ECHONOVA_LOG`, else off; `console` | See [Logging](#logging). |
| `dangerouslyAllowBrowser` | `false` | See [Proxy mode and browsers](#proxy-mode-and-browsers). |
| `maxResponseBytes` | 64 MiB | The largest successful response, or download into memory, the SDK reads. Past it: `ProtocolError`, connection closed. Downloads to a file are not capped. |
| `downloadTimeout` | `600000` | Milliseconds one download may take, retries included. Past it: `APITimeoutError` (`kind: 'total'`), no file left. `null` for no limit. |

Every API method takes per-call options as its last argument: `signal`, `timeout`, `maxRetries`, `deadline` and `headers`. `textToSpeech.generate`, `speechToText.transcribe`, `soundCleaning.clean`, both `jobs.create()`, `agents.sessions.start()`, `agents.create()`, `agents.duplicate()`, `tools.createWebhook()` and `tools.createOpenApi()` also take `idempotencyKey` and `waitTimeout` (see [Errors and retries](#errors-and-retries)).

```ts
import EchoNova from '@echonova/ai';

const client = new EchoNova();
const jobId = '...'; // a job ID from jobs.create()
const controller = new AbortController();

await client.textToSpeech.jobs.get(jobId, { timeout: 5_000, maxRetries: 0, signal: controller.signal });
const fast = client.withOptions({ timeout: 10_000 }); // a copy that shares the rate-limit state
```

`fetch` has a single deadline per attempt, so the default for each operation is 10 s to connect, plus the time to send the body, plus the time to wait for the answer. An upload is given time for its size at about 4 Mbit/s, between the write time below and 300 s (the server's own limit).

| Operation | send (s) | answer (s) | default per attempt |
|---|---|---|---|
| Get, list, delete; `agents.sessions.*`, `widgets.createTicket` | 10 | 30 | 50 s |
| `speechToText.jobs.export` | 10 | 60 | 80 s |
| `textToSpeech.jobs.create` | 10 | 30 | 50 s |
| `textToSpeech.generate` | 10 | 240 | 260 s |
| `speechToText.jobs.create` | 60 to 300 | 120 | 190 s or more |
| `speechToText.transcribe`, `soundCleaning.clean` | 60 to 300 | 600 | 670 s or more |

## Text to Speech

```ts
import EchoNova from '@echonova/ai';

const client = new EchoNova();
const text = 'أهلاً بك في إيكونوڤا';
const voiceId = '...'; // a voice ID from client.textToSpeech.voices.list()

const speech = await client.textToSpeech.generate({ text, voiceId, speed: 1.1, numSteps: 64 });

const job = await client.textToSpeech.jobs.create({ text, voiceId });
const done = await client.textToSpeech.jobs.wait(job); // polls every 3 s, for up to 20 minutes
await client.textToSpeech.jobs.download(done, { to: 'job.wav' }); // gets a fresh link first
await client.textToSpeech.jobs.delete(done);
```

Options you don't pass are not sent, so the API's defaults apply.

### Streaming

Keep one socket open and send a synthesis per sentence or reply. Audio arrives as PCM16LE mono chunks at `synth.sampleRate`, well before the whole text is spoken. `speakStream()` yields only chunks; their rate is `tts.sampleRate`, the rate of the latest synthesis to start.

```ts
import EchoNova from '@echonova/ai';

// Your app's audio output, voice activity detection and LLM text:
declare const speaker: { write(pcm: Uint8Array): void };
declare function userStartedTalking(): boolean;
declare function llmTextDeltas(): AsyncIterable<string>;

const client = new EchoNova();
const voiceId = '...'; // a voice ID from client.textToSpeech.voices.list()

await using tts = await client.textToSpeech.connect({ voiceId });
const synth = tts.synthesize('أهلاً بك، كيف يمكنني مساعدتك؟');
for await (const pcm of synth) {
  speaker.write(pcm);
  if (userStartedTalking()) break; // leaving the loop cancels the synthesis
}
const { outcome, creditsConsumed, charged } = await synth.result;

// A voice agent: LLM text in, gap-free audio out, sentence by sentence, at tts.sampleRate
for await (const pcm of tts.speakStream(llmTextDeltas())) speaker.write(pcm);

const audio = await client.textToSpeech.speak('مرحبا', { voiceId }); // one-shot: Audio with toWav()
```

A synthesis is charged per character when it starts. One stopped after its audio started (a cancel, a barge-in or a service failure) costs only the share of audio sent, at least 1 credit; `result.creditsConsumed` reports the final cost. The SDK never resends a synthesis that was sent but not started, because it may already have been charged.

## Speech to Text

`file` is a file path (Node.js, Bun, Deno), a `Blob` or `File`, bytes (`Uint8Array`, `Buffer`, `ArrayBuffer`), a stream of bytes (`ReadableStream`, a Node.js stream), or `toFile(content, name, { type })`.

```ts
import { readFile } from 'node:fs/promises';
import EchoNova, { toFile } from '@echonova/ai';

const client = new EchoNova();
const bytes = await readFile('meeting.wav');

const result = await client.speechToText.transcribe({
  file: 'call.mp3',
  language: 'ar', // optional: left out, the API detects Arabic or English ('auto')
  identifySpeakers: true,
  terminology: { keywords: ['KYC', { term: 'Emirates NBD', variants: ['امريتس ان بي دي'] }] },
});
console.log(result.transcription);
if (result.terminology) console.log(result.terminology.corrected);
for (const segment of result.segments) console.log(segment.start.toFixed(2), segment.speaker, segment.text);

const job = await client.speechToText.jobs.create({ file: toFile(bytes, 'meeting.wav'), language: 'en' });
const done = await client.speechToText.jobs.wait(job); // polls every 5 s
const srt = await client.speechToText.jobs.export(done, { format: 'srt' }); // string
const data = await client.speechToText.jobs.export(done, { format: 'json' }); // TranscriptExport
```

The SDK names the audio type from the file name (mp3, wav, flac, ogg, opus, m4a, aac, webm, amr), then from a `Blob`'s own type, then from the file's first bytes. If it can't tell, it throws `UsageError` before sending anything; set the type with `toFile(content, name, { type: 'audio/mpeg' })`.

`language` is optional everywhere, streams included: `auto` (the API's default when you leave it out) detects Arabic or English, `ar` is for Arabic and mixed Arabic/English, `en` only for wholly English speech. Results report the language as the API returns it, which can be `auto`.

Uploads are never read into memory: a path is streamed from disk (`fs.openAsBlob`) and a stream is piped through. A path, `Blob` or bytes can be sent again on a retry; a stream only while none of it has been read.

### Streaming

Send live PCM16LE mono audio and receive transcripts as each segment is cut (every 15 s of audio, or when you call `endSegment()`).

```ts
import { createReadStream } from 'node:fs';
import EchoNova from '@echonova/ai';

declare function microphone(): AsyncIterable<Uint8Array>; // your audio: PCM16LE mono at 16 kHz
const chunks = createReadStream('meeting.pcm'); // the same format, from a file

const client = new EchoNova();

await using stt = await client.speechToText.connect({ sampleRate: 16_000, language: 'ar' });
const feeding = stt.feedFrom(microphone()); // sends the audio, then stop()
for await (const event of stt) {
  if (event.type === 'transcript') console.log(event.text);
}
const summary = await feeding; // { reason, totalSeconds, creditsConsumed, jobId, savedStatus }

// Long or file-backed audio: rolls over to a new session before the session limit
for await (const event of client.speechToText.transcribeStream(chunks, { sampleRate: 16_000, language: 'en' })) {
  if (event.type === 'transcript') console.log(event.text);
}
```

Sessions never reconnect on their own; `transcribeStream()` does, replaying only audio that was never cut into a segment. Each session is saved as a Speech to Text job: `summary.jobId`, or a `session.saved` event. Streaming code loads on first use, so it costs nothing until you open a stream; its helpers (`Audio`, `pcmToWav`, `connectTts`, ...) are importable from `@echonova/ai/streaming`.

#### Live: see the words while the speaker talks

The live stream (`/v1/speech-to-text/stream/live`) takes the same audio. While someone speaks you get a `transcript.partial` event about every half second: `confirmed` words will not change, `tentative` ones may (show them greyed, and replace the previous partial with each new one). Partials are not charged or saved. When the speaker pauses for about a second, the sentence is final and arrives as a `transcript`, charged at the Live Speech to Text rate. There is no terminology on this stream.

```ts
import EchoNova from '@echonova/ai';

declare function microphone(): AsyncIterable<Uint8Array>; // your audio: PCM16LE mono at 16 kHz

const client = new EchoNova();

for await (const event of client.speechToText.transcribeLive(microphone(), { sampleRate: 16_000, language: 'ar' })) {
  if (event.type === 'transcript.partial') console.log('…', event.confirmed, event.tentative);
  if (event.type === 'transcript') console.log(event.text); // final
}

// Lower level: one session, and finish a sentence without waiting for a pause
await using live = await client.speechToText.connectLive({ sampleRate: 16_000, language: 'ar' });
const feeding = live.feedFrom(microphone());
for await (const event of live) {
  if (event.type === 'transcript') console.log(event.text);
}
console.log((await feeding).jobId);
```

`live.finishSentence()` sends `end_segment`: the sentence in progress is transcribed now. You never need it, because the server finds the pauses. `transcribeLive()` takes the options of `transcribeStream()` except `terminology` and `segmentSeconds`, plus `partials: false` to get only final sentences. It rolls over before the session limit and reconnects after a dropped connection, re-sending the audio sent since the last final sentence (at most 30 s), so no sentence is charged twice.

A browser can't send headers on a WebSocket, so there a stream takes a token in its URL: set `stream: { query: async () => ({ access_token: await getStreamToken() }) }`. The token comes from your proxy, or from `createStreamToken()` on your server when the browser connects without a proxy. See [Stream tokens](https://github.com/echonova-ai-solutions/echonova-sdks/blob/main/docs/guides/authentication.md#stream-tokens-a-browser-stream-without-a-proxy).

## Sound Cleaning

```ts
import EchoNova from '@echonova/ai';

const client = new EchoNova();

const job = await client.soundCleaning.clean({ file: 'noisy.wav', targetLufs: -16, sampleRate: 48000, bitDepth: 24 });
console.log(job.metrics?.integratedLufs, job.creditsConsumed);
await client.download(job.outputUrl, { to: 'clean.wav' });
await client.soundCleaning.jobs.delete(job);
```

## Agent sessions

Start a live voice or chat session with an agent from your server. The key needs the `agents:talk` scope.

```ts
import EchoNova from '@echonova/ai';

declare function sendToYourClient(wsUrl: string, token: string): void; // your app's own channel

const client = new EchoNova();
const agentId = '...'; // your agent's ID

const session = await client.agents.sessions.start(agentId, {
  channel: 'voice', // or 'chat'
  language: 'ar',
  variables: { name: 'Sara' }, // for the agent's {{ name }}
  firstMessage: { type: 'text', text: 'Welcome back {{ name }}' },
});
sendToYourClient(session.wsUrl, session.token); // only the client that joins the room

const { status } = await client.agents.sessions.get(agentId, session.id); // active, ended, failed, out_of_credits
await client.agents.sessions.end(agentId, session.id); // ending one that already ended is fine
for (const open of await client.agents.sessions.list(agentId)) console.log(open.id, open.startedAt); // end the ones you no longer use
```

The room `token` is a secret, returned only by `start()`. Hand it only to the client that joins the room, and don't log or store it. The SDK never logs it or copies it into an error, and `console.log(session)` in Node.js shows it as `[secret]`; `JSON.stringify(session)` keeps it. A chat session's first agent message is in `session.greeting`.

Every call sends an `Idempotency-Key`, so `start()` is retried safely: the API answers a repeat within 10 minutes with the same session and token. A busy agent throws `ConcurrencyLimitError` at once. `retryAfter` is 30 seconds when the agent, or the workspace's plan, already has as many calls or chats open at once as it allows. It is `null` when the agent reached its limit for today: waiting a moment doesn't help, try again after midnight UTC. `start()` also takes time limits, `clientTools` your app runs, and more: see [Agents and widgets](https://github.com/echonova-ai-solutions/echonova-sdks/blob/main/docs/guides/agents-and-widgets.md).

### Join the call from a browser

The SDK runs on your server, because it holds the API key. Your server starts the session and hands only `wsUrl` and `token` to the page, which joins the room with LiveKit's official [`livekit-client`](https://www.npmjs.com/package/livekit-client) package (`npm install livekit-client`). [Live sessions with an agent](https://echonova.ai/docs/developers/live-sessions) has the details.

<!-- snippet: skip (needs livekit-client, which the SDK doesn't depend on) -->
```ts
import { Room, RoomEvent, Track, type RpcInvocationData } from 'livekit-client';

declare function getJoinInfo(): Promise<{ wsUrl: string; token: string }>; // your server's endpoint
declare function showLine(who: 'user' | 'agent', text: string): void;

const room = new Room();
let micTrackSid: string | undefined;

// The agent's voice.
room.on(RoomEvent.TrackSubscribed, (track) => {
  if (track.kind === Track.Kind.Audio) document.body.append(track.attach());
});

// Transcripts of both sides. A stream's text is complete when the stream ends.
room.registerTextStreamHandler('lk.transcription', async (reader) => {
  const track = reader.info.attributes?.['lk.transcribed_track_id'];
  const text = await reader.readAll();
  showLine(track !== undefined && track === micTrackSid ? 'user' : 'agent', text);
});

// Client tools.
room.registerRpcMethod('echonova.client_tool', async (data: RpcInvocationData) => {
  const call = JSON.parse(data.payload) as { call_id?: string; name: string; arguments?: Record<string, unknown> };
  if (call.name === 'get_cart') return JSON.stringify({ items: 2 });
  if (call.name === 'show_product') return ''; // an event tool: show it, answer with ''
  throw new Error(`This page has no tool ${call.name}`);
});

const { wsUrl, token } = await getJoinInfo();
await room.connect(wsUrl, token);
// An agent track that was already in the room when you joined isn't announced again.
room.remoteParticipants.forEach((participant) =>
  participant.audioTrackPublications.forEach((publication) => {
    if (publication.track) document.body.append(publication.track.attach());
  }),
);
micTrackSid = (await room.localParticipant.setMicrophoneEnabled(true))?.trackSid;

await room.localParticipant.sendText('Where is my order?', { topic: 'lk.chat' }); // typed text, in a voice call too
await room.disconnect(); // hang up; end the session from your server as above
```

- **Transcripts.** Both sides arrive as text streams on `lk.transcription`. The `lk.transcribed_track_id` attribute names the audio track the text is for: your microphone track's SID means the user, any other track the agent.
- **Typed text.** Send it on `lk.chat`, in a voice call too.
- **Client tools.** The agent calls the RPC method `echonova.client_tool`. Its payload is JSON with the tool's `name`, its `arguments` and the call's `call_id` (the first format's `parameters` and `tool_call_id` may come too, as described on [Client tools](https://echonova.ai/docs/developers/client-tools)). As the [Flutter package](https://github.com/echonova-ai-solutions/echonova-sdks/blob/main/flutter/README.md#client-tools) does, return the answer itself as text: a string as is, any other value as JSON text. Check `data.callerIdentity` is the agent before you act on a call.
- **Event tools.** A tool with `expectsResponse` false can come through `echonova.client_tool` too, or as a `tool_called` event on `echonova.events`. Answer the call with an empty string as soon as you have acted on it.
- **The deadline.** `data.responseTimeout` is shorter than the tool's `timeoutSeconds`, because LiveKit keeps about 7 seconds of it for the round trip. Answer within it.

Widget tickets for one visitor: `await client.widgets.createTicket(publicId, { user: { id, name }, channel: 'chat', ttlSeconds: 300 })`.

## Manage agents

Create agents and manage their knowledge, tools, workflow and conversations from your server. Reads need the `agents:read` scope and changes `agents:write`; workspace tools, secrets and auth connections need `tools:write`.

```ts
import EchoNova from '@echonova/ai';

const client = new EchoNova();

const agent = await client.agents.create({
  name: 'Order help',
  systemPrompt: 'You help callers with their orders. Keep answers short.',
  voices: [{ voiceId: '...', language: 'ar' }], // an id from client.agentVoices.list()
  llmModel: '...', // a model from client.llm.models()
});
await client.agents.knowledge.addText(agent, { name: 'Delivery times', content: 'Orders ship within two working days.' });
await client.agents.update(agent, { firstMessage: 'Hello, how can I help?' }); // only the fields you set are sent
for await (const conversation of client.agents.conversations.list(agent)) console.log(conversation.id, conversation.status);
```

Workspace tools, the workflow (with `ConflictError` when someone saved it after you read it), client tools, greeting presets and transcripts are in [Managing agents](https://github.com/echonova-ai-solutions/echonova-sdks/blob/main/docs/guides/agent-management.md).

## Jobs, pages and downloads

- A job's ID is `jobId` on what `generate()`, `transcribe()` and `jobs.create()` return (they have no `id`), and `id` on a job from `jobs.get()`, `jobs.wait()`, `jobs.list()` or `soundCleaning.clean()`.
- `get`, `wait`, `delete`, `download` and `export` accept a job ID or any job object.
- `jobs.list({ offset, limit })` gives a `Page` with `items`, `total`, `hasNextPage()` and `nextPage()`. `for await (const job of client.textToSpeech.jobs.list({ limit: 100 }))` walks every page and skips jobs it has already returned (a new job shifts later pages by one).
- `jobs.wait(job, { pollInterval, timeoutMs, raiseOnFailure, signal })` throws `JobFailedError` for a failed job and `JobWaitTimeoutError` when it gives up; calling it again is safe. All `wait()` calls on one client share a budget of 80 polls a minute per endpoint.
- Download links are signed and expire. `client.download(url, { to })` sends no API key, streams to a file (Node.js, Bun, Deno) or resolves to a `Uint8Array`, and throws `DownloadExpiredError` for an expired link. `jobs.download()` gets the job again for a fresh link.
- A download into a directory never replaces an existing file with the link's name unless you pass `{ overwrite: true }`; otherwise it throws `UsageError` before anything is sent. A file path you name is always replaced. A failed download leaves no file. Bytes in memory are capped by `maxResponseBytes`, and every download by `downloadTimeout`.

## Errors and retries

```ts
import EchoNova from '@echonova/ai';

declare function alertOps(): void;
declare function retryLater(seconds: number | null): void;

const client = new EchoNova();
const text = 'أهلاً بك في إيكونوڤا';
const voiceId = '...'; // a voice ID from client.textToSpeech.voices.list()

try {
  await client.textToSpeech.generate({ text, voiceId });
} catch (err) {
  if (err instanceof EchoNova.InvalidRequestError) console.error(err.errorMessage, err.requestId);
  else if (err instanceof EchoNova.SpendingLimitError) alertOps(); // the key reached its Credit Limit: never retried
  else if (err instanceof EchoNova.RateLimitError) retryLater(err.retryAfter); // still limited after automatic retries
  else if (err instanceof EchoNova.JobWaitTimeoutError) await client.textToSpeech.jobs.wait(err.jobId); // still running
  else if (err instanceof EchoNova.APIStatusError || err instanceof EchoNova.APIConnectionError) {
    // Still failing after the automatic retries (RequestInProgressError: the first request is still running).
    // The same key gets the first result, without a second charge:
    await client.textToSpeech.generate({ text, voiceId }, { idempotencyKey: err.idempotencyKey });
  } else throw err;
}
```

Every error class is also exported by name (`import { RateLimitError } from '@echonova/ai'`), and `instanceof` works across the ESM and CommonJS builds.

The SDK retries connection failures, rate limits and temporary outages, with backoff, and **never runs a paid request twice**:

- `textToSpeech.generate`, `textToSpeech.jobs.create`, `speechToText.transcribe`, `speechToText.jobs.create`, `soundCleaning.clean`, `agents.sessions.start`, `agents.create`, `agents.duplicate`, `tools.createWebhook` and `tools.createOpenApi` send an `Idempotency-Key`: a new random one per call, the same on every retry. The API runs a key's request once and answers repeats with the first result, so these calls are also retried after a lost response or a 500, 502, 503 or 504. Pass `idempotencyKey` to choose the key, for example to retry from another process: within 24 hours (10 minutes for a session start) the same key gets the first result without a second charge. Their API status and connection errors carry the key as `idempotencyKey`. A key reused for a different request is an `InvalidRequestError`.
- The other requests that may have run, such as `agents.sessions.end()`, are never sent again: the API takes no key for them. Such errors carry `mayHaveExecuted: true` and `sentAt`. That includes agent-management changes, such as `agents.update()`, `agents.archive()` and `restore()`, `agents.tools.attach()` and `detach()`, and the `PUT` and `PATCH` calls (`agents.workflow.saveDraft()`, `agents.knowledge.setRag()`, ...). `DELETE` calls such as `agents.clientTools.remove()` are retried, so a retry can throw `NotFoundError` although the first try succeeded. See [Managing agents](https://github.com/echonova-ai-solutions/echonova-sdks/blob/main/docs/guides/agent-management.md#retries). To recover a job without its key, `jobs.findCandidates()` lists the jobs created since a given time (skipping jobs made on a stream). It never picks one for you.

These calls also wait for a request that is still running, for up to `waitTimeout` milliseconds per call (default 20 minutes, within any `deadline`), counted from the first time they have to wait:

- When the first request with the key is still running (a 409), the SDK sends it again every 5 s, or after `Retry-After` when that is longer, without using up `maxRetries`. Past `waitTimeout` it throws `RequestInProgressError`, with the key.
- When the job of `generate`, `transcribe` or `clean` is still processing after 220 s, the API answers `202`. The SDK then polls the job (every 3 s for Text to Speech, 5 s otherwise, with your extra headers, sharing the polling budget of `jobs.wait()`) and returns the job as the usual result, with `jobId`, without uploading again. Past `waitTimeout` it throws `JobWaitTimeoutError` with the `jobId`; a failed job throws `JobFailedError`.

After a `429` with `Retry-After`, the client holds further calls to that endpoint until the wait is over, instead of sending more.

## Response metadata

```ts
import EchoNova from '@echonova/ai';

const client = new EchoNova();
const jobId = '...'; // a job ID from jobs.create()

const { data: job, response, requestId, rateLimit } = await client.textToSpeech.jobs.get(jobId).withResponse();
console.log(response.status, requestId, rateLimit);

client.rateLimits; // the last rate-limit headers seen, per operation
```

Every result has `requestId`. Results mirror the API's JSON, including fields this SDK version doesn't know yet. Fields the API leaves out are `undefined`; fields it documents as nullable may also be `null`.

## Proxy mode and browsers

Never ship an API key in a browser or mobile app. Instead, run a small proxy on your backend that adds the key (see [`proxy-examples/`](../proxy-examples)), and point the SDK at it:

```ts
import EchoNova from '@echonova/ai';

declare function sessionToken(): Promise<string>; // your app's own credentials

const client = new EchoNova({
  baseURL: 'https://api.example.com/echonova',
  auth: async () => ({ Authorization: `Bearer ${await sessionToken()}` }),
});
```

With `auth` set, `ECHONOVA_API_KEY` is not read, so the key never reaches your proxy by accident.

In a browser, a browser worker or a React Native app, passing an API key throws `UnsupportedEnvironmentError`, because anyone using the app could read it. Proxy mode works in browsers. `dangerouslyAllowBrowser: true` turns the check off, for internal tools only.

## Logging

Set `logLevel` (`'debug'`, `'info'`, `'warn'`, `'error'`) or `ECHONOVA_LOG=debug`. The SDK logs the method, route, status, request ID, attempt and timing. It never logs your API key, request or response bodies, or the query string of a download link. Pass `logger` to send the lines somewhere other than `console`.

## Development

```bash
cd js
npm ci
npm run typecheck
npm test               # unit and conformance tests (no network, no API key)
npm run build
npm run lint:package   # attw, publint, ESM and CommonJS smoke tests, size budget
npm run smoke:runtime  # the built package against a local mock API: REST, both streams, errors, file paths
bun scripts/smoke-runtime.mjs            # the same on Bun
deno run -A scripts/smoke-runtime.mjs    # and on Deno
npm install --prefix /tmp/workerd miniflare && ECHONOVA_SMOKE_MINIFLARE=/tmp/workerd npm run smoke:workerd  # in workerd
npm install --prefix /tmp/edge edge-runtime && ECHONOVA_SMOKE_EDGE_RUNTIME=/tmp/edge npm run smoke:edge     # in Vercel's edge-runtime
```

The runtime smoke tests run against a local mock of the API, so they need no network or API key. The table under [Requirements](#requirements) is what they verify: Node.js 22, Bun 1.4, Deno 2.9 and workerd (with and without `nodejs_compat`). Vercel Edge is checked in Vercel's `edge-runtime` emulator, not on Vercel itself: REST works there, and opening a stream or using a file path fails with `UnsupportedEnvironmentError`.

Tests read the shared contract in [`../spec`](../spec): the vendored API specs, the error rules, the parameter mapping and the test vectors every EchoNova SDK must pass.

## License

MIT. See [LICENSE](LICENSE).
