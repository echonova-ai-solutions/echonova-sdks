# Changelog

## 0.2.0

Live agent sessions and stream tokens:

- `agents.sessions.start` takes `language`, `variables`, `firstMessage`, `idleTimeoutSeconds`, `maxPauseSeconds`, `clientTools`, `callType` and `draftWorkflow`.
- `agents.sessions.start` sends an `Idempotency-Key`, so it is retried safely after a lost response or a server error. It was never retried before.
- `agents.sessions.list` returns an agent's open sessions.
- `widgets.createTicket` takes `variables` and `firstMessage`.
- `speechToText.createStreamToken` and `textToSpeech.createStreamToken` return a one-use `StreamToken`, so a browser can open a live stream without a proxy.
- `verifyWebhook` parses `session.ended`, `session.transcript_ready` and `webhook.test`. **Breaking:** an exhaustive `switch` over `WebhookEvent` needs cases for them.
- `verifyWebhook` accepts the `job.completed` of a file without speech, whose `transcription` is empty. It was refused before.
- `AgentTranscriptReady.transcript`: the `session.transcript_ready` webhook carries the transcript when it is small enough (else `null`; fetch `transcriptUrl`).

Agent management, for servers. See [Managing agents](https://github.com/echonova-ai-solutions/echonova-sdks/blob/main/docs/guides/agent-management.md).

- `agents.list`, `listAll`, `get`, `create`, `update`, `compare`, `duplicate`, `archive` and `restore`.
- `agents.conversations` (`list`, `listAll`, `get`, `transcript`, `recording`) and `agents.testRuns` (`list`, `get`).
- `agents.knowledge` (`list`, `addText`, `addWeb`, `setRag`) and `agents.tools` (`list`, `attach`, `detach`, `setAssignments`).
- `agents.workflow` (`get`, `saveDraft`, `publish`, `discard`, `remove`). The document is a plain map; `saveDraft` sends it as JSON text with the `revision` you read.
- `agents.clientTools` (`list`, `create`, `update`, `remove`), `agents.greetingPresets` (`list`, `put`, `remove`), `agents.variables` (`usage`, `rename`) and `agents.widget.get`.
- New services on the client: `tools` (`list`, `listAll`, `get`, `createWebhook`, `createOpenApi`, `previewOpenApi`), `secrets`, `authConnections`, `agentVoices` and `llm` (`models`, `estimate`).
- Every method that takes an agent ID also takes an agent object.
- `agents.create`, `agents.duplicate`, `tools.createWebhook` and `tools.createOpenApi` send an `Idempotency-Key`, so a lost response is retried without making a second agent or tool.
- The new `PUT` and `PATCH` calls are not sent again after a lost response, and their errors report `mayHaveExecuted`.
- `ConflictException`, a subclass of `InvalidRequestException`: a `409` "The workflow was changed elsewhere, reload and try again". It is never retried.
- Webhooks: when a `job.*` or `spending.*` body names its event in `type` (the signed part), `verifyWebhook` refuses a delivery whose `X-Webhook-Event` names another event. Bodies without `type`, from before the API sent it, get the shape checks as before. At most 10 `v1` signatures are checked; a header with more is refused before any HMAC.
- `download` and successful REST responses are limited to `maxResponseBytes` (64 MiB by default) and throw `ProtocolException` with rule `response_too_large` past it. Downloads have a total deadline, `downloadTimeout` (10 minutes by default; `null` turns it off), that deletes the partial file.
- **Behaviour change:** `downloadTo` into a folder no longer replaces an existing file whose name comes from the link; pass `overwrite: true` to allow it. A file path you name is still replaced.
- Live Speech to Text: `speechToText.transcribeLive(source, sampleRate: …)` and `speechToText.connectLive(…)` (an `SttLiveSession` with `finishSentence()`) stream `PartialTranscript` events (`confirmed`, `tentative`, `language`, `audioSeconds`) about every half second and a final `Transcript` per sentence. `partials: false` keeps only the finals. No terminology on this stream.
- `agents.sessions.get` and `end` also return the session's language, variables and why it ended (`AgentSessionDetail`).
- A busy agent throws `ConcurrencyLimitException` with `retryAfter`, and the start is not retried.

## 0.0.3

Fixes webhook verification, which rejected every real delivery. Upgrade before you rely on `verifyWebhook`.

- `verifyWebhook` verifies [Standard Webhooks](https://www.standardwebhooks.com) v1 signatures, as EchoNova has sent them since 2026-11-10: the `webhook-id`, `webhook-timestamp` and `webhook-signature` headers, an HMAC-SHA256 of `{id}.{timestamp}.{body}` keyed with the base64-decoded secret, and one `v1,` entry per active secret. 0.0.2 expected the old `X-Webhook-Timestamp` and `X-Webhook-Signature` headers and failed with the reason `headers`.
- A delivery is valid when any of its signatures matches any of your secrets, so a secret rotation in the portal works with only the new secret.
- Secrets decode from either base64 alphabet, with or without the `whsec_` prefix. A secret that isn't base64 throws `ArgumentError`.
- **Breaking:** every event has a `webhookId`, and `dedupeKey` is now that ID instead of a key built from the body. It stays the same when a delivery is retried. `UnknownWebhookEvent` has one too.

## 0.0.2

Security fixes. Upgrading is recommended.

- `verifyWebhook` checks that a delivery's body matches its event. The signature doesn't cover the `X-Webhook-Event` header, so a signed delivery could otherwise be replayed under another event name:
  - a `job.completed` must carry its result (`audioUrl` or `transcription`);
  - a `job.failed` must not carry one;
  - `spending.warning` and `spending.exhausted` must carry finite `creditsUsed` and `creditLimit`. These two events share a body shape, so one can still be relabelled as the other until the API signs the event name.
- `verifyWebhook` refuses a timestamp header longer than 15 characters before parsing it.
- A path ID of `.` or `..` throws `UsageException` before any request is sent, like an empty one.
- When `downloadTo` is given a directory, it names the file `download` if the link's file name contains `:` or a control character.
- A plain `http` base URL to a host other than this machine logs a warning once, because the API key or auth headers would cross the network unencrypted.
- At most 64 KiB of an error response's body is read.
- The `httpClient` documentation says that streams don't use it: they open their own connection with the platform's proxy and certificate settings.

## 0.0.1

- `EchoNova(apiKey:)` for server-side Dart and `EchoNova.proxy(baseUrl:, auth:)` for Flutter apps, which call your own backend so the API key never ships in the app.
- Text to Speech: `generate`, `voices.list`, and `jobs.create`, `get`, `list`, `listAll`, `delete`, `wait`, `download`, `downloadTo` and `findCandidates`.
- Speech to Text: `transcribe`, and `jobs.create`, `get`, `list`, `listAll`, `delete`, `wait`, `export`, `exportJson` and `findCandidates`.
- Sound Cleaning: `clean`, and `jobs.get`, `list`, `listAll`, `delete`, `download` and `downloadTo`.
- Website widgets: `widgets.createTicket`.
- Agent sessions: `agents.sessions.start`, `get` and `end`. The room token is kept out of `toString()` and out of exceptions.
- Uploads from bytes, streams and (except on the web) paths, with the audio type named from the file extension or the file's first bytes.
- Typed, immutable results that keep the API's JSON in `raw` and the response's `requestId`. Unknown statuses and channels are kept as they are.
- `Page` results with `nextPage()`, and `listAll()` streams that skip jobs they already returned.
- Retries that never resend a request that may already have run, a shared throttle per endpoint, rate-limit preflight, per-call `RequestOptions` and a total `deadline`.
- Idempotency keys: `textToSpeech.generate`, `speechToText.transcribe` and `soundCleaning.clean` send an `Idempotency-Key` (a new UUID per call, or `RequestOptions(idempotencyKey:)`), the same on every retry, so they are retried safely after a lost response or a 500, 502, 503 or 504. Their exceptions carry `idempotencyKey`.
- `RequestInProgressException` (409): the first request with the same key is still running. The SDK sends the request again with the key every 5 s (or after a longer `Retry-After`), and throws it only when the wait runs out, or at once for an upload it can't send again. `retryDisabledReason` (`body_not_replayable`), on status and connection exceptions, says why a request wasn't sent again.
- A synchronous call the API answers with `202 Processing` waits for its job and returns the usual result. `RequestOptions(waitTimeout:)` bounds this wait and the in-progress one (default 20 minutes, never past the call's `deadline`).
- `textToSpeech.generate` reads for 240 s, so the API's `202` (at 220 s) can arrive.
- Speech to Text `language` is optional (`auto`, `ar` or `en`) on `transcribe`, `jobs.create`, `connect` and `transcribeStream`; left out, the API detects Arabic or English.
- `…WithResponse` methods returning `RawResponse` (status, headers, request ID, rate limit).
- Downloads of signed links without credentials; an expired link throws `DownloadExpiredException`.
- Webhook verification with `verifyWebhook`.
- Streaming Text to Speech (`textToSpeech.connect`, `speak`): synthesize, enqueue, `speakStream` for LLM text, cancel and interrupt, `Stream<Uint8List>` audio, and the final cost of every synthesis. `TtsSession.sampleRate` gives the rate of `speakStream` audio.
- `streamKeepalive` on `EchoNova` and `EchoNova.proxy`: the stream keepalive interval (default 30 s); `null` turns keepalive off.
- Streaming Speech to Text (`speechToText.connect`, `transcribeStream`): framed audio with backpressure, segments, terminology, `stop`, saved sessions (`SessionSaved`, `jobId`), and rollover past the session limit.
- Flutter web streaming through a proxy, authenticated with cookies or `EchoNova.proxy(streamQuery:)`. The `auth` hook isn't called for streams there, since a browser can't send its headers.
- Connection errors name the server they couldn't reach: `EchoNova`, or your proxy's host.
- `Audio` and WAV helpers.
