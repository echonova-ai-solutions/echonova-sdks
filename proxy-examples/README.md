# EchoNova reference proxies

Small servers you run on your own backend so that browser, Flutter and mobile apps can use EchoNova **without ever holding your API key**.

| Proxy | Stack | Folder |
|---|---|---|
| FastAPI | Python 3.11+, FastAPI, httpx, websockets | [`fastapi/`](fastapi/) |
| Express | Node 22.19+, Express 5, ws, undici | [`express/`](express/) |

Both behave the same way and pass the same test cases. Pick the one that matches your backend, or read them as a blueprint for your own framework. They don't depend on any EchoNova SDK.

## Why a proxy

An EchoNova API key (`ek_…`) can spend your credits. Anything shipped inside an app can be extracted from it, so **a key must never be in a browser bundle, a mobile app or a desktop app**. Browsers also can't set the `Authorization` header on a WebSocket, so they can't open the streaming endpoints with a key at all.

The proxy sits between your apps and EchoNova:

```
app (your user's session)  ──►  your proxy  ──►  api.echonova.ai (your API key)
                                 checks the user
                                 applies a quota
                                 adds the key
```

1. The app calls the proxy with **its own credentials**: your session cookie or your access token.
2. The proxy checks the user (the `authenticate` hook), their quota (the `quota` hook) and, on a job's routes, that the job is theirs (the `jobs` store).
3. It removes the app's credentials, adds `Authorization: Bearer <API key>` and forwards the call. Uploads, downloads and WebSocket frames are streamed, never held in memory.
4. It relays EchoNova's answer: the same status code and body, and only a short list of safe headers.

## Point the SDKs at the proxy

Every SDK has a proxy mode: a base URL on your server and an `auth` callback that supplies **your** credentials instead of an API key. With the proxy mounted under `/echonova` on `https://api.myapp.com`:

**Python**

```python
from echonova import EchoNova


def access_token() -> str: ...  # your user's access token


client = EchoNova(
    base_url="https://api.myapp.com/echonova",
    auth=lambda: {"Authorization": f"Bearer {access_token()}"},
)
```

**TypeScript / JavaScript**

```ts
import EchoNova from '@echonova/ai';

declare function accessToken(): Promise<string>; // your user's access token

const client = new EchoNova({
  baseURL: 'https://api.myapp.com/echonova',
  auth: async () => ({ Authorization: `Bearer ${await accessToken()}` }),
});
```

In a browser that authenticates with a cookie instead, pass `auth: () => ({})` (no extra headers: the cookie does the work) and make the SDK's requests carry cookies across origins: `fetch: (url, init) => fetch(url, { ...init, credentials: 'include' })`. No `apiKey` is set, so the SDK's browser guard doesn't apply.

**Dart / Flutter**

```dart
import 'package:echonova_ai/echonova_ai.dart';

Future<String> accessToken() async => '...'; // your user's access token

final client = EchoNova.proxy(
  baseUrl: Uri.parse('https://api.myapp.com/echonova'),
  auth: () async => {'Authorization': 'Bearer ${await accessToken()}'},
);
```

The SDKs derive the stream URLs from the base URL (`wss://api.myapp.com/echonova/v1/text-to-speech/stream`), so streaming goes through the proxy too.

### WebSockets in browsers

Browsers can't add headers to a WebSocket. The proxy accepts two other ways to identify the user on a stream:

- **A cookie.** The browser sends your session cookie with the WebSocket upgrade when the proxy is on your site (same site, or a cookie scoped to it).
- **A short-lived token in the URL.** The app first calls `POST /echonova/stream-token` with its normal credentials and gets `{"token": "…", "expiresIn": 60}`. It then opens the stream with `?access_token=<token>` added to the URL within 60 seconds. A token opens **one** stream: get a new one for each connection (the SDKs' stream `query` hook is called for every connection). The proxy takes `access_token` out of the URL before it forwards the upgrade or logs anything.

Apps that can set headers (server-side, mobile, desktop) just send their `Authorization` header on the upgrade, like on REST calls.

## What the proxy does

**Forwards only the EchoNova speech API and agent calls (an allow-list, never an open proxy).**
- 13 REST routes of Text to Speech, Speech to Text and Sound Cleaning, and the 4 agent session routes (start, list, get, end), each with its own method. A test checks the list against [`spec/openapi.json`](../spec/openapi.json).
- The three job lists (`GET /v1/text-to-speech/jobs`, `/v1/speech-to-text/jobs`, `/v1/sound-cleaning/jobs`) are left out on purpose: every user's calls reach EchoNova with the same key, so a list would show each user everyone's jobs. `jobs.list()` and `find_candidates()` / `findCandidates()` therefore get `404` through the proxy. `generate`, `transcribe` and `clean` still retry safely, with their `Idempotency-Key`. To show a user their jobs, list them from your own records (see the `jobs` store below).
- The 3 streams: `/v1/text-to-speech/stream`, `/v1/speech-to-text/stream` and the live `/v1/speech-to-text/stream/live`. Only the documented Speech to Text query parameters (`sample_rate`, `language`, `encoding`) are passed on. The live stream gets the same checks as the others: the origin check, single-use stream tokens and the `isActive` / `is_active` re-check.
- Agent sessions, for voice calls in apps (`client.agents.sessions.connect` in the Flutter package):
  - forwarded only for the agents you list in `ECHONOVA_AGENT_IDS`, none by default;
  - a session is only its starter's to read or end, like a job; anyone else gets the API's `404 Session not found`;
  - the list of an agent's open sessions (`GET /v1/agents/{agentId}/sessions`, `client.agents.sessions.list`), which lets an app find a session it lost, holds **only the caller's own sessions**. EchoNova answers every open session of the agent, whoever started it, so the proxy reads the answer whole and keeps only the sessions its `jobs` store records as the caller's. A session started elsewhere (the dashboard, another backend) is never listed. If the proxy can't read the answer as a list of sessions, the app gets `502` and nothing of it;
  - the start body may hold only the fields in `SESSION_START_FIELDS` (channel, language, variables, first message, time limits, client tools). Any other field gets `400`, and so does any variable not listed in `APP_VARIABLES` (none by default) or starting with `secret__`. So does a `{{ name }}` placeholder whose variable isn't listed there, or one with a default: EchoNova fills it with the agent's own value, and the app sees the result. Set the variables that say who the user is on your backend, from its own sign-in. An app user can send any value in an allowed field, so remove the ones your backend should decide.

  Starting a session spends workspace credits and returns a room token, which goes only to the app that started it. A session is recorded for the user who started it even when their app hangs up before the answer. Keep the limits in mind: each start is one call of the user's quota, and EchoNova allows 10 starts a minute for the whole key, so all your users share them.
- Widget tickets (`POST /v1/widgets/{publicId}/tickets`) are left out on purpose. Your backend mints them directly for a visitor.
- Anything else is `404`. A known route with the wrong method is `405`, with an `Allow` header. Path parameters must be a single plain segment (`[A-Za-z0-9_-]`), so an encoded `../` can't reach another route.

**Authenticates your user, then applies a quota.** Both are hooks you replace (see each proxy's README):
- `authenticate(request)` returns your user's id, or nothing for `401`. The demo version accepts one static token (`PROXY_DEMO_TOKEN`) as a Bearer header or a cookie. **Replace it.**
- `isActive(userId)` / `is_active(user_id)` says whether a user may still stream. A stream token carries no session of its own, so the proxy asks this hook when a token opens a stream (`401` when it says no). It also asks it for every open stream once per stream token lifetime (60 s), and closes the stream of a user who is no longer active with `1008`. If the hook fails (throws) 3 times in a row, the proxy can no longer confirm the user and closes the stream with `1011`; a successful answer resets the count. The demo version keeps every user active. **Replace it** when your users can be signed out or blocked.
- `quota` allows N requests a minute per user (`429` with `Retry-After`) and caps concurrent streams per user and in total (`429 Too many concurrent streams`). Your EchoNova workspace limits each kind of stream on its own, across everything that uses it: `concurrentTtsStreams` for Text to Speech and `concurrentSttStreams` for Speech to Text, set by your plan (10 and 10 when the plan sets none). The demo's total cap (`PROXY_MAX_STREAMS_TOTAL`, 10) counts both kinds together, so it stays under both limits.

**Keeps each user's jobs to that user.** EchoNova sees one workspace, not your users, so the proxy keeps track itself:
- When a call that creates a job succeeds (`POST /v1/text-to-speech`, `/v1/text-to-speech/sync`, `/v1/speech-to-text`, `/v1/speech-to-text/sync`, `/v1/sound-cleaning`, including a `202` that is still processing), the proxy records the job's id as the caller's before it relays the answer. So does a Speech to Text stream (the segment stream or the live one), from its `session.started` and `session.saved` messages.
- Reading, exporting or deleting a job that isn't the caller's gets `404` with the API's own message for an unknown job (`TTS Job not found`, `STT Job not found`, `Clean Job not found`), so a user can't even tell that someone else's job exists. Nothing is sent to EchoNova.
- A job can have several owners: the API returns the same job when two users send the same input. One owner's delete removes only their own access, and the proxy answers it without calling EchoNova. The job is deleted at EchoNova only when its last owner deletes it.
- The owner check and the delete are one step: while the last owner's delete is at EchoNova, the job can't be recorded for anyone. If the API hands that job to another user in the meantime (for the same input), that user gets `503` and retries, and gets a new job instead of one that is about to disappear.
- The records live in the `jobs` store you pass in. The default, `InMemoryJobOwners`, is a demo: it keeps the 100,000 newest jobs in one process and forgets them on restart, after which those jobs are `404` for their owners too. **Replace it** with a table in your database (the store has four methods: `record`, `isOwner` / `is_owner`, `beginDelete` / `begin_delete` and `endDelete` / `end_delete`). Make `beginDelete` one transaction.
- The app's `Idempotency-Key` is scoped to the user before it is forwarded: EchoNova receives the hex HMAC-SHA256 of the user's id and the key, signed with `PROXY_STREAM_TOKEN_SECRET`. The same user retrying with the same key gets the first result; another user sending the same key can't. A key the API would refuse (more than 200 characters, spaces, non-ASCII) is passed on unchanged, so the app gets the API's own `400`.

**Handles the key.**
- The key comes only from `ECHONOVA_API_KEY`. It is never accepted from the app, never returned and never logged.
- Request headers are copied from an allow-list (`Accept`, `Content-Type`, `Content-Length`, `Idempotency-Key`, the app's `User-Agent`). `Idempotency-Key` lets the SDKs retry a synthesis, transcription or cleaning safely through the proxy; it is scoped to the user (see above). The app's `Authorization`, `Cookie`, hop-by-hop and any other headers are dropped.
- Response headers are copied from an allow-list: `Content-Type`, `Content-Disposition`, `Retry-After`, `X-RateLimit-*` and `X-Request-Id`. The proxy adds `Cache-Control: no-store`.
- The proxy refuses to start if `ECHONOVA_UPSTREAM_URL` isn't `https://` (local test servers excepted), so the key never travels in clear text. It never follows redirects.

**Streams everything.**
- Request bodies go upstream as they arrive, so a 150 MiB upload never sits in memory. The tests send 150 MiB and check both chunked transfer and memory use. Uploads larger than `PROXY_MAX_UPLOAD_BYTES` (160 MiB by default) are refused with `413`.
- Responses stream back with EchoNova's status code. The exceptions are small JSON bodies read whole (up to 8 MiB): the answer to a job-creating call, so that its job is recorded before the app can ask for it, and an agent's session list, so that only the caller's sessions are relayed. If EchoNova's answer is cut off midway, the proxy drops the app's connection, so a partial download can never look complete.
- Upstream timeouts: 10 s to connect, 600 s to read. **Synchronous calls (`…/sync`, Sound Cleaning) can take several minutes on long audio.** Make sure your load balancer and your app's HTTP client allow that, or use the async job routes for long files.

**Relays WebSockets faithfully.**
- The app's upgrade is held until EchoNova accepts the proxy's own. If EchoNova refuses (401, 402, 403, 429, 503, …), the app gets **the same status, JSON body and safe headers**, so the SDK raises the same error as it would without a proxy.
- Text and binary frames are relayed in both directions, in order. A side that can't keep up slows the other one down (backpressure) instead of filling the proxy's memory.
- Close codes and reasons are repeated on the other side: `4002`, `4029`, `4008`, `1011`, `1008`, `1001` and the rest. The SDKs rely on them to report the right error.

  | One side… | The other side gets |
  |---|---|
  | closes with a code and reason | the same code and reason |
  | closes without a code (1005) | `1000` |
  | drops without a close frame (1006) | dropped too (the SDK sees `1006`) |
  | the proxy stops | `1012` on both sides |

**Also:** CORS for the origins you list (with credentials, for cookies); a `403` for requests carrying any other `Origin`, which blocks cross-site form posts and WebSockets that would ride on your users' cookies; `X-Request-Id` propagation (the app's id is forwarded, EchoNova's is returned); `GET /healthz`; and JSON log lines without secrets.

Errors the proxy produces itself use the EchoNova error shape, `{"data": null, "success": false, "statusCode": …, "errorMessage": "…"}`, so the SDKs handle them like API errors:

| Status | `errorMessage` | When |
|---|---|---|
| 400 | `<field> can't be set from the app` | a session start with a field, variable or `{{ }}` placeholder apps may not send |
| 401 | `Unauthorized` | `authenticate` returned nothing, or a stream token is invalid, expired or already used, or its user is no longer active |
| 403 | `Origin not allowed` | the request's `Origin` isn't in `PROXY_ALLOWED_ORIGINS` |
| 404 | `Route not found` | not on the allow-list |
| 404 | `TTS Job not found`, `STT Job not found`, `Clean Job not found` | the job isn't the caller's (or the `jobs` store doesn't know it) |
| 405 | `Method not allowed` | known route, wrong method (see `Allow`) |
| 413 | `Request body too large` | over `PROXY_MAX_UPLOAD_BYTES`, or a session start over 64 KiB |
| 426 | `This route needs a WebSocket upgrade` | a stream route called without an upgrade |
| 429 | `Too many requests` + `Retry-After` | the user's per-minute quota |
| 429 | `Too many concurrent streams` | the user's (or the proxy's) stream cap |
| 500 | `Internal server error` | a hook threw; details stay in the server log |
| 502 | `Bad gateway: …` | EchoNova's connection failed after the request was sent, it answered with a redirect, or its session list wasn't a list of sessions |
| 503 | `The EchoNova API is temporarily unavailable. Try again.` | the proxy couldn't connect, so nothing was sent and a retry is safe |
| 504 | `Gateway timeout: …` | no answer within the read timeout |

## Breaking changes

If you upgrade a proxy built from an earlier version of these examples:

- **The `jobs` store has a new interface.** `hasOtherOwners` / `has_other_owners` and `release` were replaced by `beginDelete` / `begin_delete` and `endDelete` / `end_delete` (see "Keeps each user's jobs to that user" above), and `record` may now return `false`. Update your store before you upgrade: the proxy checks for the four methods at startup and refuses to start without them.
- **Stream tokens have 4 parts instead of 3** (user, expiry, a random nonce, the signature), and each opens one stream. An old and a new proxy instance reject each other's tokens even with the same `PROXY_STREAM_TOKEN_SECRET`, so upgrade every instance together. Tokens live 60 s, so apps only need to fetch a new one.

## Configuration (both proxies)

| Variable | Default | Meaning |
|---|---|---|
| `ECHONOVA_API_KEY` | required | Your API key. Keep it in a secrets manager or your platform's secret store. |
| `ECHONOVA_UPSTREAM_URL` | `https://api.echonova.ai` | The API host, without a path. The proxy doesn't read the SDKs' `ECHONOVA_BASE_URL`: set this one to reach another environment, or the key goes to `https://api.echonova.ai`. |
| `PROXY_PREFIX` | `/echonova` | Path the proxy is mounted under. Apps use `https://<your host><prefix>` as their base URL. |
| `PROXY_ALLOWED_ORIGINS` | none | Comma-separated web origins allowed to call the proxy from a browser, e.g. `https://app.example.com`. Include the proxy's own origin if your web app is served from it. |
| `PROXY_DEMO_TOKEN` | none | Demo auth only. Without it (and without your own `authenticate` hook) the proxy refuses to start. |
| `PROXY_SESSION_COOKIE` | `session` | Cookie name the demo auth reads. |
| `PROXY_STREAM_TOKEN_SECRET` | random per process | Signs stream tokens and scopes `Idempotency-Key` to each user. Set the same value on every instance, and keep it across restarts: with a new secret, a retried create runs (and is charged) again. |
| `PROXY_REQUESTS_PER_MINUTE` | `60` | Demo quota: requests per user per minute (streams count too). |
| `PROXY_MAX_STREAMS_PER_USER` | `2` | Demo quota: concurrent streams per user. |
| `PROXY_MAX_STREAMS_TOTAL` | `10` | Demo quota: concurrent streams for the whole proxy, TTS and STT together. |
| `PROXY_MAX_UPLOAD_BYTES` | `167772160` (160 MiB) | Largest request body accepted. |
| `ECHONOVA_AGENT_IDS` | none | Comma-separated agent IDs whose sessions apps may start, list, read and end. Without it, the agent session routes answer `404`. |
| `HOST`, `PORT` | `127.0.0.1`, `8080` | Where the proxy listens. Use `HOST=0.0.0.0` in a container. |

## Security checklist

Before you deploy:

- [ ] **Allow-list:** delete the routes your app doesn't use from the route table. Never add a catch-all route.
- [ ] **User auth:** replace the demo `authenticate` hook with your real session or token check. Unset `PROXY_DEMO_TOKEN`.
- [ ] **Sign-out and blocking:** pass an `isActive` / `is_active` hook that returns false for a user who is signed out or blocked, so their open streams close and their unused stream tokens stop working.
- [ ] **Job ownership:** replace `InMemoryJobOwners` with a store in your database, so every instance knows who owns each job and agent session, and nothing is forgotten on restart. Never add the job list routes back: list a user's jobs from your own records.
- [ ] **Agents:** list only the agents your app calls in `ECHONOVA_AGENT_IDS`, and decide in `authenticate` which users may start a call. For sessions the key needs only the `agents:talk` scope: with `agents:read` too, reading a session shows the app the values of the agent's variables.
- [ ] **Quotas:** set limits that match what one user should be able to spend. With more than one proxy instance, move the counters to a shared store (Redis, your database). Remember the workspace-wide stream limits, one for each kind: `concurrentTtsStreams` and `concurrentSttStreams` (10 each when your plan sets none).
- [ ] **Origins:** list your exact web origins in `PROXY_ALLOWED_ORIGINS`. Never use a wildcard. Set session cookies with `Secure`, `HttpOnly` and `SameSite=Lax` (or `Strict`).
- [ ] **HTTPS only:** serve the proxy over HTTPS and the streams over `wss://`, behind a load balancer or reverse proxy that terminates TLS. Allow long requests (several minutes) and long-lived WebSockets (up to 30 minutes) there.
- [ ] **Logging:** keep the proxy's logs as they are: no bodies, no query strings, no headers. Don't turn on debug logging for the HTTP or WebSocket libraries in production; they print headers, including the API key.
- [ ] **The key:** keep it only in the server's environment or secrets manager, give it access only to the services you use and a spending limit, and **rotate it**: create a new key, deploy it, then delete the old one. Rotate at once if it may have leaked.
- [ ] **Stream tokens and idempotency keys:** keep the stream token lifetime short (60 s) and set `PROXY_STREAM_TOKEN_SECRET` from your secrets manager, the same on every instance. Each instance remembers the tokens it has seen used; with several instances, a token could open one stream on each within its lifetime, so share that record (Redis) if it matters to you. It also scopes `Idempotency-Key` to each user, so don't rotate it while retries may be in flight.
- [ ] **Webhooks** don't go through this proxy: receive them on your server and verify their signature with the SDK.

## Running the tests

The tests start a fake EchoNova API (HTTP and WebSocket) on `127.0.0.1` and never call the real one.

```bash
cd proxy-examples/fastapi && uv sync && uv run ruff check . && uv run pytest
cd proxy-examples/express && npm ci && npm run typecheck && npm test
```
