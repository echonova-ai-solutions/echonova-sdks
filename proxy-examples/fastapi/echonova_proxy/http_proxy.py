"""REST relay: allow-list, end-user auth, quota, job ownership, key injection, streaming both ways."""

from __future__ import annotations

import asyncio
import contextlib
import json
import logging
import time
from collections.abc import AsyncIterator, Callable

import httpx
from starlette.background import BackgroundTask
from starlette.requests import ClientDisconnect, Request
from starlette.responses import Response, StreamingResponse

from .common import (
    FORWARDED_REQUEST_HEADERS,
    MESSAGES,
    UNEXPECTED_REDIRECT,
    Proxy,
    error_body,
    request_id,
    safe_response_headers,
    scoped_idempotency_key,
    strip_prefix,
    user_agent,
)
from .log import log_event
from .routes import (
    AGENT_NOT_FOUND,
    AGENT_SESSIONS,
    JOB_CREATING_ROUTES,
    JOB_NOT_FOUND,
    MAX_SESSION_START_BODY,
    SESSION_LIST_ROUTE,
    SESSION_NOT_FOUND,
    SESSION_START_ROUTE,
    STREAM_ROUTES,
    StartRefused,
    agent_id_of,
    created_job_id,
    is_job_id,
    job_id_of,
    match_rest,
    product_of,
    session_id_of,
    session_list,
    session_start_body,
)

# A job-creating answer is read whole before it is relayed, to record its job for the user before
# the app can ask for it. These answers are small JSON; a longer one is relayed unrecorded.
MAX_JOB_RESPONSE = 8 * 1024 * 1024


class BodyTooLarge(Exception):
    pass


def proxy_error(status: int, rid: str, message: str | None = None, headers: dict[str, str] | None = None) -> Response:
    return Response(
        error_body(status, message or MESSAGES[status]),
        status_code=status,
        media_type="application/json",
        headers={"x-request-id": rid, "cache-control": "no-store", **(headers or {})},
    )


def _deleted(rid: str) -> Response:
    """The API's own answer to a successful job delete."""
    return Response(
        b'{"success":true,"statusCode":200,"errorMessage":null,"data":{"deleted":true}}',
        media_type="application/json",
        headers={"x-request-id": rid, "cache-control": "no-store"},
    )


async def handle_http(request: Request) -> Response:
    proxy: Proxy = request.app.state.proxy
    settings = proxy.settings
    started = time.perf_counter()
    rid = request_id(request.headers.get("x-request-id"))
    fields: dict[str, object] = {"method": request.method, "request_id": rid}

    def done(response: Response, **extra: object) -> Response:
        fields.update(extra, status=response.status_code, ms=round((time.perf_counter() - started) * 1000))
        log_event("http", logging.WARNING if response.status_code >= 500 else logging.INFO, **fields)
        return response

    raw_path = (request.scope.get("raw_path") or request.scope["path"].encode()).decode("latin-1")
    path = strip_prefix(raw_path, settings.prefix)
    if path is None:
        return done(proxy_error(404, rid))
    if path in STREAM_ROUTES:
        return done(proxy_error(426, rid), route=path)
    route = match_rest(request.method, path)
    if not route.allowed:
        return done(proxy_error(404, rid))
    if not route.found:
        return done(proxy_error(405, rid, headers={"allow": ", ".join(route.allowed)}), route=path)
    fields["route"] = route.template

    user = await proxy.authenticate(request)
    if not user:
        return done(proxy_error(401, rid))
    fields["user"] = user
    retry_after = await proxy.quota.allow_request(user)
    if retry_after is not None:
        return done(proxy_error(429, rid, headers={"retry-after": str(retry_after)}))

    # One workspace key serves every user: a job is only its creator's to read, export or delete.
    # Someone else's job gets the API's own answer for an unknown job, so its existence stays hidden.
    product = product_of(path)
    job_id = job_id_of(str(route.template), path)
    if job_id is not None and not await proxy.jobs.is_owner(product, job_id, user):
        return done(proxy_error(404, rid, JOB_NOT_FOUND[product]), outcome="not_owner")
    creates_job = (request.method, route.template) in JOB_CREATING_ROUTES

    # Agent sessions: only the agents you listed, and a session is only its starter's.
    agent_id = agent_id_of(str(route.template), path)
    session_id = session_id_of(str(route.template), path)
    starts_session = (request.method, route.template) == SESSION_START_ROUTE
    lists_sessions = (request.method, route.template) == SESSION_LIST_ROUTE
    if agent_id is not None and agent_id not in settings.agent_ids:
        return done(proxy_error(404, rid, AGENT_NOT_FOUND), outcome="agent_not_allowed")
    if session_id is not None and not await proxy.jobs.is_owner(AGENT_SESSIONS, session_id, user):
        return done(proxy_error(404, rid, SESSION_NOT_FOUND), outcome="not_owner")
    if starts_session:
        creates_job, product = True, AGENT_SESSIONS
    deletes_job = job_id is not None and request.method == "DELETE"
    # The owner check and the delete are one step (begin_delete): while the delete is at EchoNova,
    # nobody can be recorded as an owner of the job. See JobOwners in hooks.py.
    if deletes_job and not await proxy.jobs.begin_delete(product, job_id, user):
        # Another user owns this job too (the API returned it for the same input), so it stays at
        # EchoNova for them. For this user it is gone, as if the API had deleted it.
        return done(_deleted(rid), outcome="released")
    response: Response | None = None
    try:
        response = await _forward(
            request, proxy, rid, fields, done, user, product, path, creates_job, starts_session, lists_sessions
        )
        return response
    finally:
        if deletes_job and job_id is not None:
            # A delete's answer is EchoNova's own status: 2xx means the job is gone there.
            deleted = response is not None and 200 <= response.status_code < 300
            await proxy.jobs.end_delete(product, job_id, user, deleted)


async def _forward(
    request: Request,
    proxy: Proxy,
    rid: str,
    fields: dict[str, object],
    done: Callable[..., Response],
    user: str,
    product: str,
    path: str,
    creates_job: bool,
    starts_session: bool,
    lists_sessions: bool,
) -> Response:
    settings = proxy.settings

    headers = {name: request.headers[name] for name in FORWARDED_REQUEST_HEADERS if name in request.headers}
    if "idempotency-key" in headers:
        headers["idempotency-key"] = scoped_idempotency_key(
            headers["idempotency-key"], user, settings.stream_token_secret
        )
    headers.update(
        {
            "authorization": f"Bearer {settings.api_key}",
            "user-agent": user_agent(request.headers.get("user-agent")),
            "x-request-id": rid,
            "accept-encoding": "identity",
        }
    )
    body: AsyncIterator[bytes] | bytes | None = None
    body_done = asyncio.Event()
    length = request.headers.get("content-length")
    if starts_session:
        # Read the small JSON body whole, to refuse the fields apps may not set.
        try:
            raw = b"".join([chunk async for chunk in _limited(request, MAX_SESSION_START_BODY, body_done)])
        except BodyTooLarge:
            return done(proxy_error(413, rid))
        except ClientDisconnect:
            return done(Response(status_code=499), outcome="client_closed")
        try:
            body = session_start_body(raw)
        except StartRefused as refused:
            return done(proxy_error(400, rid, str(refused)))
        headers["content-type"] = "application/json"
        headers["content-length"] = str(len(body))
        body_done.set()
    elif request.method == "POST" and (length is not None or "transfer-encoding" in request.headers):
        if length is not None:
            if not length.isdigit():
                return done(proxy_error(400, rid, "Invalid Content-Length"))
            if int(length) > settings.max_upload_bytes:
                return done(proxy_error(413, rid))
            headers["content-length"] = length  # streamed as-is; otherwise chunked
        body = _limited(request, settings.max_upload_bytes, body_done)
    else:
        body_done.set()

    query = request.scope.get("query_string", b"").decode("latin-1")
    url = settings.upstream_url + path + (f"?{query}" if query else "")
    # Encoded here: httpx refuses a str value that isn't ASCII, and an app can send one.
    encoded = {name: value.encode("latin-1") for name, value in headers.items()}
    upstream_request = proxy.client.build_request(request.method, url, headers=encoded, content=body)

    # Wait for EchoNova's answer, but stop if the app hangs up first. EchoNova still finishes
    # (and charges) work it has started; there is just no one left to relay the answer to.
    send = asyncio.ensure_future(proxy.client.send(upstream_request, stream=True))
    hangup = asyncio.ensure_future(_wait_for_disconnect(request, body_done))
    try:
        # A started session is recorded for its starter even when the app has hung up: they can
        # still find it and end it.
        await asyncio.wait({send} if starts_session else {send, hangup}, return_when=asyncio.FIRST_COMPLETED)
    finally:
        hung_up = starts_session and hangup.done()
        hangup.cancel()
        if not send.done():
            send.cancel()
            await asyncio.wait({send})
    if send.cancelled() or (hung_up and send.exception() is not None):
        return done(Response(status_code=499), outcome="client_closed")
    try:
        upstream = send.result()
    except BodyTooLarge:
        return done(proxy_error(413, rid))
    except ClientDisconnect:
        return done(Response(status_code=499), outcome="client_closed")
    except (httpx.ConnectError, httpx.ConnectTimeout, httpx.PoolTimeout) as exc:
        return done(proxy_error(503, rid), upstream_error=type(exc).__name__)
    except httpx.TimeoutException as exc:
        return done(proxy_error(504, rid), upstream_error=type(exc).__name__)
    except httpx.HTTPError as exc:
        return done(proxy_error(502, rid), upstream_error=type(exc).__name__)

    if upstream.is_redirect:
        # The API doesn't redirect; the proxy never follows one (it could lead the key elsewhere).
        await upstream.aclose()
        return done(proxy_error(502, rid, UNEXPECTED_REDIRECT), upstream_status=upstream.status_code)

    ok = upstream.is_success
    kept: list[bytes] = []  # the start of a job-creating answer, read before anything is relayed
    complete = False
    chunks = upstream.aiter_bytes()
    if creates_job and ok:
        size = 0
        try:
            async for chunk in chunks:
                kept.append(chunk)
                size += len(chunk)
                if size > MAX_JOB_RESPONSE:
                    break
            else:
                complete = True
        except httpx.HTTPError as exc:
            await upstream.aclose()
            return done(proxy_error(502, rid), upstream_error=type(exc).__name__)
        created = created_job_id(b"".join(kept)) if complete else None
        if created is None:
            log_event("job.unrecorded", logging.WARNING, route=fields["route"], request_id=rid)
        elif await proxy.jobs.record(product, created, user) is False:
            # The API handed back a job that its last owner is deleting right now. A retry gets a new one.
            await upstream.aclose()
            return done(proxy_error(503, rid), outcome="job_being_deleted")
    if hung_up:
        await upstream.aclose()
        return done(Response(status_code=499), outcome="client_closed")

    response_headers = safe_response_headers(upstream.headers.multi_items())
    upstream_rid = upstream.headers.get("x-request-id")
    if upstream_rid is None:
        response_headers.append(("x-request-id", rid))
    response_headers.append(("cache-control", "no-store"))
    if lists_sessions and ok:
        # The list holds every user's sessions of the agent: relay the caller's, never the list as it came.
        try:
            raw = await _read_whole(chunks, MAX_JOB_RESPONSE)
        except (httpx.HTTPError, BodyTooLarge) as exc:
            return done(proxy_error(502, rid), upstream_error=type(exc).__name__)
        finally:
            await upstream.aclose()
        listed = session_list(raw)
        if listed is None:
            return done(proxy_error(502, rid), outcome="session_list_unreadable")
        _, sessions = listed
        mine = [
            session
            for session in sessions
            if isinstance(session, dict)
            and is_job_id(session.get("id"))
            and await proxy.jobs.is_owner(AGENT_SESSIONS, session["id"], user)
        ]
        # A fresh envelope: any other top-level field of the list (a count, a meta block) may describe other users.
        answer = {"data": mine, "success": True, "statusCode": upstream.status_code, "errorMessage": None}
        owned = Response(json.dumps(answer).encode(), upstream.status_code, headers=dict(_merge(response_headers)))
        return done(owned, upstream_request_id=upstream_rid)
    if complete:
        await upstream.aclose()
        response: Response = Response(
            b"".join(kept), status_code=upstream.status_code, headers=dict(_merge(response_headers))
        )
        return done(response, upstream_request_id=upstream_rid)
    response = StreamingResponse(
        _relay(upstream, fields, kept, chunks),
        status_code=upstream.status_code,
        headers=dict(_merge(response_headers)),
        background=BackgroundTask(upstream.aclose),
    )
    return done(response, upstream_request_id=upstream_rid)


async def _limited(request: Request, limit: int, finished: asyncio.Event) -> AsyncIterator[bytes]:
    """The app's request body, chunk by chunk, never held in memory as a whole."""
    total = 0
    async for chunk in request.stream():
        total += len(chunk)
        if total > limit:
            raise BodyTooLarge
        if chunk:
            yield chunk
    finished.set()


async def _read_whole(chunks: AsyncIterator[bytes], limit: int) -> bytes:
    """A small upstream answer, whole; BodyTooLarge past limit."""
    kept: list[bytes] = []
    size = 0
    async for chunk in chunks:
        size += len(chunk)
        if size > limit:
            raise BodyTooLarge
        kept.append(chunk)
    return b"".join(kept)


async def _wait_for_disconnect(request: Request, body_done: asyncio.Event) -> None:
    await body_done.wait()  # the body belongs to the upload until it is fully read
    while (await request.receive())["type"] != "http.disconnect":
        pass


async def _relay(
    upstream: httpx.Response, fields: dict[str, object], kept: list[bytes], chunks: AsyncIterator[bytes]
) -> AsyncIterator[bytes]:
    try:
        for chunk in kept:
            yield chunk
        async for chunk in chunks:
            yield chunk
    except httpx.HTTPError as exc:
        log_event(
            "http.upstream_cut",
            logging.WARNING,
            route=fields.get("route"),
            request_id=fields.get("request_id"),
            error=type(exc).__name__,
        )
        # Re-raise so the server aborts the connection: the app must see a failed download,
        # never a shortened body that looks complete.
        raise
    finally:
        with contextlib.suppress(Exception):
            await upstream.aclose()


def _merge(headers: list[tuple[str, str]]) -> list[tuple[str, str]]:
    seen: dict[str, str] = {}
    for name, value in headers:
        seen[name] = f"{seen[name]}, {value}" if name in seen else value
    return list(seen.items())
