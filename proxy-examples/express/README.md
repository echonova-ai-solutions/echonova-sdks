# EchoNova proxy: Express

A reference backend proxy that lets your apps use EchoNova while the API key stays on your server. Start with [the overview](../README.md): it explains what the proxy does, how to point the SDKs at it and what to check before you deploy.

Node 22.19+, with Express 5, ws, and undici (its `fetch`, with an `Agent` for the timeouts). Plain JavaScript with JSDoc types, checked by `tsc`.

## Run it

```bash
cd proxy-examples/express
npm ci
export ECHONOVA_API_KEY=ek_...                          # your key, from a secret store
export PROXY_DEMO_TOKEN=$(openssl rand -hex 32)         # demo auth only: replace the hook
export PROXY_ALLOWED_ORIGINS=http://localhost:3000      # your web app, if any
npm start                                               # http://127.0.0.1:8080/echonova
```

Try it:

```bash
curl http://127.0.0.1:8080/healthz
curl -H "Authorization: Bearer $PROXY_DEMO_TOKEN" http://127.0.0.1:8080/echonova/v1/text-to-speech/voices
```

All settings are environment variables; see [Configuration](../README.md#configuration-both-proxies). Run it behind a TLS-terminating load balancer or reverse proxy.

## Plug in your authentication, quota and job store

```js
import { InMemoryQuota, createProxy, settingsFromEnv } from './src/index.js';

const proxy = createProxy(settingsFromEnv(), {
  // Return your user's id, or null for 401. req is an Express request on REST calls and a
  // plain Node IncomingMessage on WebSocket upgrades: use req.headers.
  authenticate: async (req) => {
    const session = await mySessions.fromCookieHeader(req.headers.cookie); // or verify a JWT
    return session?.userId ?? null;
  },
  quota: new InMemoryQuota({ requestsPerMinute: 30, maxStreamsPerUser: 1 }),
  // Who owns which job, in your database (a table of product, job id and user id).
  jobs: {
    record: (product, jobId, userId) => myJobs.insert({ product, jobId, userId }),
    isOwner: async (product, jobId, userId) => (await myJobs.find({ product, jobId, userId })) !== null,
    // In one transaction: if others own the job, drop this user and return false (the job stays);
    // otherwise mark it as being deleted and return true (the proxy deletes it at EchoNova).
    beginDelete: (product, jobId, userId) => myJobs.beginDelete({ product, jobId, userId }),
    endDelete: (product, jobId, userId, deleted) => myJobs.endDelete({ product, jobId, userId, deleted }),
  },
  // false for a user who is signed out or blocked: their stream tokens stop working, open streams close.
  isActive: async (userId) => (await myUsers.find(userId))?.active ?? false,
});
await proxy.listen(8080, '0.0.0.0');
```

- `authenticate` runs for every REST call and every WebSocket upgrade. On upgrades, a valid `?access_token=` stream token is accepted instead of your hook. A token opens one stream, and only while `isActive` returns true for its user.
- `isActive(userId)` is called when a stream token opens a stream, and for every open stream once per stream token lifetime (60 s): `false` refuses the stream with `401` or closes it with `1008`. When it throws 3 times in a row on an open stream, the stream is closed with `1011`. Without it, every user stays active.
- `quota` is any object with `allowRequest(userId)`, `acquireStream(userId)` and `releaseStream(userId)` (see `src/hooks.js`). `InMemoryQuota` keeps its counters in one process: with several instances, implement the same three methods on Redis or your database.
- `jobs` is any object with `record`, `isOwner`, `beginDelete` and `endDelete` (the `JobOwners` type in `src/hooks.js`); `createProxy` refuses to start without all four. The proxy calls `record` when a call or a Speech to Text stream (segment or live) creates a job for the user, and `isOwner` before it forwards a job's get, delete or export (`false` is a `404`). It also asks `isOwner` for each session in an agent's session list, and relays only the caller's own sessions. A job can have several owners, because the API returns the same job when two users send the same input. On a delete, `beginDelete` checks the other owners and starts the delete in one step: `false` means others own the job, so the proxy answers the delete itself and the job stays for them. `true` means the job is now marked as being deleted: the proxy forwards the delete, then calls `endDelete` with whether it succeeded. While the mark is set, `record` returns `false` for that job, and the proxy answers that create with `503` so the app retries. The default, `InMemoryJobOwners`, keeps the newest 100,000 jobs in one process and forgets them on restart: **replace it**.
- With your own hook, `PROXY_DEMO_TOKEN` isn't needed. Without either, `createProxy` throws.

To add the proxy to an existing Express server instead of `proxy.listen`, add `proxy.app` after your own routes (it answers `404` for anything it doesn't relay) and hand it the WebSocket upgrades under the prefix:

```js
app.use(proxy.app);
server.on('upgrade', (req, socket, head) => {
  if (req.url?.startsWith('/echonova/')) proxy.handleUpgrade(req, socket, head);
});
```

Call `await proxy.close()` when the server stops: it closes open streams (`1012` to both sides) and the upstream connection pool.

## Files

| File | What it holds |
|---|---|
| `src/routes.js` | The allow-list, and which routes create a job. Delete the routes you don't use. |
| `src/hooks.js` | The demo `authenticate` hook and the demo `InMemoryJobOwners` store (**replace both**), and `InMemoryQuota`. |
| `src/http-proxy.js` | REST relay: checks, job ownership, key injection, streaming in both directions. |
| `src/ws-proxy.js` | WebSocket relay: handshake mirroring, frames, backpressure, close codes, the job a stream creates. |
| `src/app.js` | `createProxy`, CORS and the cross-site origin check, `/healthz`, `/stream-token`. |
| `src/tokens.js` | Short-lived stream tokens (same format as the FastAPI proxy). |
| `src/config.js` | Settings and their checks. |
| `src/log.js` | JSON logs. |
| `src/server.js` | `npm start`. |

## Notes

- undici gives up waiting for response headers after 300 s by default. The proxy passes its own `Agent` (connect 10 s, read 600 s), because synchronous EchoNova calls on long audio can take several minutes. The proxy calls undici's `fetch`, not Node's built-in one, so `fetch` and the `Agent` are always the same undici version.
- Calls to EchoNova use HTTP/1.1 (`allowH2: false`), so each request in flight, such as a large upload, has its own connection. undici 8 would otherwise negotiate HTTP/2.
- Uploads are sent with `redirect: 'error'`. With any other redirect mode, `fetch` keeps a copy of the request body for a possible redirect, which holds the whole upload in memory. The upload test measures this.
- The server's `requestTimeout` is raised to 15 minutes, so a 150 MiB upload from a slow connection isn't cut off.
- Outbound calls don't use `HTTPS_PROXY`. If your servers reach the internet through an egress proxy, pass a matching dispatcher (undici's `ProxyAgent`) and a WebSocket `agent`.

## Test

```bash
npm run typecheck && npm run format:check && npm test
```

The tests (`node:test`) run the proxy and a fake EchoNova API (HTTP and WebSocket) as real servers on `127.0.0.1`. They cover the allow-list (checked against `spec/openapi.json` and `spec/asyncapi.json`), key injection, header filtering, user auth, quotas, job ownership (another user's job is `404`), per-user idempotency keys, a 150 MiB upload (chunked, with peak memory checked), a 64 MiB download, WebSocket relaying in both directions with backpressure, close codes, refused handshakes, CORS, shutdown, and logs without secrets.
