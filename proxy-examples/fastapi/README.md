# EchoNova proxy: FastAPI

A reference backend proxy that lets your apps use EchoNova while the API key stays on your server. Start with [the overview](../README.md): it explains what the proxy does, how to point the SDKs at it and what to check before you deploy.

Python 3.11+, with FastAPI, uvicorn, httpx and websockets.

## Run it

```bash
cd proxy-examples/fastapi
uv sync
export ECHONOVA_API_KEY=ek_...                          # your key, from a secret store
export PROXY_DEMO_TOKEN=$(openssl rand -hex 32)         # demo auth only: replace the hook
export PROXY_ALLOWED_ORIGINS=http://localhost:3000      # your web app, if any
uv run python -m echonova_proxy                         # http://127.0.0.1:8080/echonova
```

Try it:

```bash
curl http://127.0.0.1:8080/healthz
curl -H "Authorization: Bearer $PROXY_DEMO_TOKEN" http://127.0.0.1:8080/echonova/v1/text-to-speech/voices
```

All settings are environment variables; see [Configuration](../README.md#configuration-both-proxies).

`python -m echonova_proxy` runs uvicorn with the settings the proxy expects: JSON logs, no access log (it would print query strings), uvicorn's default WebSocket implementation (`websockets-sansio`), a 1 MiB WebSocket frame limit (the API's own), and no WebSocket compression. If you start uvicorn yourself, keep those settings (`--ws websockets-sansio --ws-max-size 1048576 --ws-per-message-deflate false --no-access-log`). Run it behind a TLS-terminating load balancer or reverse proxy.

## Plug in your authentication, quota and job store

<!-- snippet: skip (my_sessions, my_jobs and my_users stand for your own session store and database) -->
```python
from starlette.requests import HTTPConnection

from echonova_proxy import InMemoryQuota, Settings, create_app


async def authenticate(conn: HTTPConnection) -> str | None:
    """Return your user's id, or None for 401. conn is a Request or a WebSocket."""
    session = await my_sessions.load(conn.cookies.get("session"))  # or verify a JWT from conn.headers
    return session.user_id if session else None


class DatabaseJobOwners:
    """Who owns which job, in your database (a table of product, job id and user id)."""

    async def record(self, product: str, job_id: str, user_id: str) -> None:
        await my_jobs.insert(product=product, job_id=job_id, user_id=user_id)

    async def is_owner(self, product: str, job_id: str, user_id: str) -> bool:
        return await my_jobs.exists(product=product, job_id=job_id, user_id=user_id)

    async def begin_delete(self, product: str, job_id: str, user_id: str) -> bool:
        # In one transaction: if others own the job, drop this user and return False (the job
        # stays); otherwise mark it as being deleted and return True (the proxy deletes it at EchoNova).
        return await my_jobs.begin_delete(product=product, job_id=job_id, user_id=user_id)

    async def end_delete(self, product: str, job_id: str, user_id: str, deleted: bool) -> None:
        await my_jobs.end_delete(product=product, job_id=job_id, user_id=user_id, deleted=deleted)


async def is_active(user_id: str) -> bool:
    """False for a user who is signed out or blocked: their stream tokens stop working, open streams close."""
    return await my_users.is_active(user_id)


app = create_app(
    Settings.from_env(),
    authenticate=authenticate,
    quota=InMemoryQuota(requests_per_minute=30, max_streams_per_user=1),
    jobs=DatabaseJobOwners(),
    is_active=is_active,
)
```

- `authenticate` runs for every REST call and every WebSocket upgrade. On upgrades, a valid `?access_token=` stream token is accepted instead of your hook. A token opens one stream, and only while `is_active` returns `True` for its user.
- `is_active(user_id)` is called when a stream token opens a stream, and for every open stream once per stream token lifetime (60 s): `False` refuses the stream with `401` or closes it with `1008`. When it raises 3 times in a row on an open stream, the stream is closed with `1011`. Without it, every user stays active.
- `quota` is any object with `allow_request(user_id)`, `acquire_stream(user_id)` and `release_stream(user_id)` (see `hooks.py`). `InMemoryQuota` keeps its counters in one process: with several workers or instances, implement the same three methods on Redis or your database.
- `jobs` is any object with `record`, `is_owner`, `begin_delete` and `end_delete` (the `JobOwners` protocol in `hooks.py`); `create_app` refuses to start without all four. The proxy calls `record` when a call or a Speech to Text stream (segment or live) creates a job for the user, and `is_owner` before it forwards a job's get, delete or export (`False` is a `404`). It also asks `is_owner` for each session in an agent's session list, and relays only the caller's own sessions. A job can have several owners, because the API returns the same job when two users send the same input. On a delete, `begin_delete` checks the other owners and starts the delete in one step: `False` means others own the job, so the proxy answers the delete itself and the job stays for them. `True` means the job is now marked as being deleted: the proxy forwards the delete, then calls `end_delete` with whether it succeeded. While the mark is set, `record` returns `False` for that job, and the proxy answers that create with `503` so the app retries. The default, `InMemoryJobOwners`, keeps the newest 100,000 jobs in one process and forgets them on restart: **replace it**.
- With your own hook, `PROXY_DEMO_TOKEN` isn't needed. Without either, `create_app` refuses to build the app.

You can serve `app` on its own, or mount it at `/` inside an existing FastAPI app, after your own routes: `my_app.mount("/", app)`.

## Files

| File | What it holds |
|---|---|
| `echonova_proxy/routes.py` | The allow-list, and which routes create a job. Delete the routes you don't use. |
| `echonova_proxy/hooks.py` | The demo `authenticate` hook and the demo `InMemoryJobOwners` store (**replace both**), and `InMemoryQuota`. |
| `echonova_proxy/http_proxy.py` | REST relay: checks, job ownership, key injection, streaming in both directions. |
| `echonova_proxy/ws_proxy.py` | WebSocket relay: handshake mirroring, frames, close codes, the job a stream creates. |
| `echonova_proxy/app.py` | `create_app`, CORS and the cross-site origin check, `/healthz`, `/stream-token`. |
| `echonova_proxy/tokens.py` | Short-lived stream tokens (same format as the Express proxy). |
| `echonova_proxy/config.py` | Settings and their checks. |
| `echonova_proxy/log.py` | JSON logs, and redaction of library log lines. |

## Notes

- uvicorn 0.53 or later is required (`pyproject.toml` says so). Earlier versions of its default WebSocket implementation don't wait for a slow app to read, so the proxy would buffer audio for it without limit. The backpressure tests catch this.
- Outbound calls honour the standard `HTTPS_PROXY` and `NO_PROXY` variables (httpx and websockets both read them), in case your servers reach the internet through an egress proxy.
- Logs carry only the exception type, never its message or traceback, because those can quote request data. Debug logging for httpx, httpcore and websockets is capped at warnings for the same reason.
- uvicorn 0.54 logs "ASGI callable returned without completing handshake" after each WebSocket upgrade refused with an HTTP response. The proxy filters out that false alarm; the refusal itself is logged as `ws.rejected`.

## Test

```bash
uv run ruff check . && uv run ruff format --check . && uv run pytest
```

The tests run the proxy and a fake EchoNova API (HTTP and WebSocket) as real servers on `127.0.0.1`. They cover the allow-list (checked against `spec/openapi.json` and `spec/asyncapi.json`), key injection, header filtering, user auth, quotas, job ownership (another user's job is `404`), per-user idempotency keys, a 150 MiB upload (chunked, with peak memory checked), a 64 MiB download, WebSocket relaying in both directions with backpressure, close codes, refused handshakes, CORS, shutdown, mounting inside another app, and logs without secrets.
