"""The allow-list matches the public API spec, and path matching can't be steered elsewhere."""

from __future__ import annotations

import json
from pathlib import Path

import pytest

from echonova_proxy.routes import (
    JOB_CREATING_ROUTES,
    REST_ROUTES,
    SESSION_LIST_ROUTE,
    SESSION_START_ROUTE,
    STREAM_ROUTES,
    StartRefused,
    agent_id_of,
    created_job_id,
    job_id_of,
    match_rest,
    product_of,
    session_id_of,
    session_job_id,
    session_list,
    session_start_body,
)
from echonova_proxy.tokens import StreamTokenLedger, mint_stream_token, verify_stream_token

SPEC = Path(__file__).resolve().parents[3] / "spec"
needs_spec = pytest.mark.skipif(not (SPEC / "openapi.json").exists(), reason="run inside the SDK repo (needs spec/)")

SPEECH_PREFIXES = ("/v1/text-to-speech", "/v1/speech-to-text", "/v1/sound-cleaning")
# Left out on purpose: with one workspace key behind every user, a list would show everyone's jobs.
JOB_LISTS = {("GET", "/v1/text-to-speech/jobs"), ("GET", "/v1/speech-to-text/jobs"), ("GET", "/v1/sound-cleaning/jobs")}


AGENT_SESSIONS = {
    ("POST", "/v1/agents/{agentId}/sessions"),
    ("GET", "/v1/agents/{agentId}/sessions"),
    ("GET", "/v1/agents/{agentId}/sessions/{sessionId}"),
    ("POST", "/v1/agents/{agentId}/sessions/{sessionId}/end"),
}


@needs_spec
def test_rest_allow_list_is_the_speech_routes_without_the_job_lists_and_the_agent_sessions() -> None:
    spec = json.loads((SPEC / "openapi.json").read_text(encoding="utf-8"))
    operations = {
        (method.upper(), path)
        for path, item in spec["paths"].items()
        for method in item
        if method in {"get", "post", "put", "patch", "delete"}
    }
    speech = {op for op in operations if op[1].startswith(SPEECH_PREFIXES)}
    assert speech >= JOB_LISTS
    assert operations >= AGENT_SESSIONS
    assert set(REST_ROUTES) == (speech - JOB_LISTS) | AGENT_SESSIONS
    assert len(REST_ROUTES) == 17
    # Everything else in the spec stays server-side only: widget tickets, which your backend mints
    # for a visitor, and the agent-management API, which only your backend uses.
    management = ("/v1/agents", "/v1/agent-voices", "/v1/tools", "/v1/secrets", "/v1/auth-connections", "/v1/llm/")
    # Not in the SDKs yet, so not forwarded either.
    management += ("/v1/subscription", "/v1/dialect-classification")
    others = {path for _, path in operations - speech - AGENT_SESSIONS}
    assert "/v1/widgets/{publicId}/tickets" in others
    assert all(path.startswith(management) for path in others - {"/v1/widgets/{publicId}/tickets"}), others


@needs_spec
def test_stream_allow_list_matches_the_asyncapi_channels_and_their_query() -> None:
    spec = json.loads((SPEC / "asyncapi.json").read_text(encoding="utf-8"))
    channels = {c["address"]: c for c in spec["channels"].values()}
    assert set(STREAM_ROUTES) == set(channels)
    for address, params in STREAM_ROUTES.items():
        query = channels[address].get("bindings", {}).get("ws", {}).get("query", {}).get("properties", {})
        assert set(params) == set(query)


@pytest.mark.parametrize(
    ("method", "path", "template"),
    [
        ("POST", "/v1/text-to-speech/sync", "/v1/text-to-speech/sync"),
        ("GET", "/v1/speech-to-text/jobs/65a1b2c3d4e5f60718293a4b/export", "/v1/speech-to-text/jobs/{jobId}/export"),
        ("DELETE", "/v1/sound-cleaning/jobs/abc", "/v1/sound-cleaning/jobs/{jobId}"),
    ],
)
def test_match(method: str, path: str, template: str) -> None:
    assert match_rest(method, path).template == template


@pytest.mark.parametrize(
    "path",
    [
        "/v1/widgets/w1/tickets",
        "/v1/text-to-speech/jobs/..%2F..%2Fwidgets%2Fw1%2Ftickets",
        "/v1/text-to-speech/jobs/%2e%2e",
        "/v1/text-to-speech/jobs/a/b",
        "/v1/text-to-speech/sync/",
        "/v1//text-to-speech/sync",
        "/v2/text-to-speech/sync",
        "/v1/text-to-speech/jobs/" + "a" * 129,
    ],
)
def test_unknown_or_crafted_paths_do_not_match(path: str) -> None:
    assert match_rest("GET", path).allowed == ()
    assert match_rest("POST", path).allowed == ()


def test_wrong_method_reports_the_allowed_ones() -> None:
    result = match_rest("PUT", "/v1/text-to-speech/jobs/abc")
    assert not result.found
    assert result.allowed == ("GET", "DELETE")


def test_stream_token_round_trip_and_shared_vector() -> None:
    # The Express proxy's tests check the same vector: both proxies accept each other's tokens.
    token = mint_stream_token("user-42", b"vector-secret", 60, now=1_700_000_000, nonce=bytes([7]) * 16)
    assert token == "dXNlci00Mg.1700000060.BwcHBwcHBwcHBwcHBwcHBw.Wlg781opyFEiH1sS1tJOjeJ0ppz3EQtZNQJLUDb82jo"
    assert verify_stream_token(token, b"vector-secret", now=1_700_000_059) == "user-42"
    # The old three-part format (no nonce) is refused: such a token could be used more than once.
    old = "dXNlci00Mg.1700000060.Ezl3zLWTzcJfGhuqAcZyIvWhytL4KhcAwd-1sBKasUg"
    assert verify_stream_token(old, b"vector-secret", now=0) is None
    # The ledger hands out the user once; a second use of the same token is refused.
    ledger = StreamTokenLedger()
    assert ledger.redeem(token, b"vector-secret", now=1_700_000_001) == "user-42"
    assert ledger.redeem(token, b"vector-secret", now=1_700_000_001) is None
    assert verify_stream_token(token, b"vector-secret", now=1_700_000_060) is None  # expired
    assert verify_stream_token(token, b"other-secret", now=1_700_000_000) is None  # forged
    assert verify_stream_token(token.replace("dXNlci00Mg", "dXNlci00Mw"), b"vector-secret", now=0) is None
    assert verify_stream_token("garbage", b"vector-secret") is None


@pytest.mark.parametrize("path", ["/v1/text-to-speech/jobs", "/v1/speech-to-text/jobs", "/v1/sound-cleaning/jobs"])
def test_the_job_lists_are_not_routes(path: str) -> None:
    assert match_rest("GET", path).allowed == ()


def test_every_job_creating_route_is_an_allowed_post() -> None:
    assert set(REST_ROUTES) >= JOB_CREATING_ROUTES
    assert {method for method, _ in JOB_CREATING_ROUTES} == {"POST"}


def test_job_ids_are_read_from_routes_answers_and_stream_messages() -> None:
    assert product_of("/v1/speech-to-text/jobs/abc/export") == "speech-to-text"
    assert job_id_of("/v1/speech-to-text/jobs/{jobId}/export", "/v1/speech-to-text/jobs/abc/export") == "abc"
    assert job_id_of("/v1/text-to-speech/voices", "/v1/text-to-speech/voices") is None

    def answer(data: object) -> bytes:
        return json.dumps({"data": data, "success": True}).encode()

    assert created_job_id(answer({"jobId": "job-1", "status": "processing"})) == "job-1"
    assert created_job_id(answer({"id": "clean-1", "status": "completed"})) == "clean-1"
    assert created_job_id(answer({"jobId": "../widgets"})) is None
    assert created_job_id(answer(None)) is None
    assert created_job_id(b"not json") is None
    assert session_job_id(json.dumps({"type": "session.started", "jobId": "stt-1"})) == "stt-1"
    assert session_job_id(json.dumps({"type": "session.saved", "jobId": "stt-1", "status": "saved"})) == "stt-1"
    assert session_job_id(json.dumps({"type": "transcript.final", "jobId": "stt-1", "text": "session."})) is None
    assert session_job_id(json.dumps({"type": "session.started"})) is None


def test_agent_session_routes_name_their_agent_and_session() -> None:
    start = "/v1/agents/{agentId}/sessions"
    end = "/v1/agents/{agentId}/sessions/{sessionId}/end"
    assert ("POST", start) == SESSION_START_ROUTE
    assert match_rest("POST", "/v1/agents/agt_1/sessions").template == start
    assert match_rest("POST", "/v1/agents/agt_1/sessions/ses_1/end").template == end
    assert agent_id_of(start, "/v1/agents/agt_1/sessions") == "agt_1"
    assert session_id_of(start, "/v1/agents/agt_1/sessions") is None
    assert session_id_of(end, "/v1/agents/agt_1/sessions/ses_1/end") == "ses_1"
    assert agent_id_of("/v1/text-to-speech/sync", "/v1/text-to-speech/sync") is None
    # Other agent routes (the agent-management API) are not forwarded.
    assert match_rest("GET", "/v1/agents/agt_1").allowed == ()
    assert match_rest("PUT", "/v1/agents/agt_1/sessions").allowed == ("POST", "GET")
    assert ("GET", match_rest("GET", "/v1/agents/agt_1/sessions").template) == SESSION_LIST_ROUTE
    assert agent_id_of(SESSION_LIST_ROUTE[1], "/v1/agents/agt_1/sessions") == "agt_1"
    assert match_rest("POST", "/v1/agents/..%2Fx/sessions").allowed == ()


def test_the_start_body_may_hold_only_the_fields_apps_may_set() -> None:
    allowed = {
        "channel": "voice",
        "language": "ar",
        "variables": {},
        "first_message": {"type": "none"},
        "idle_timeout_seconds": 60,
        "max_pause_seconds": 0,
        "client_tools": [{"name": "show", "description": "Shows it"}],
    }
    assert json.loads(session_start_body(json.dumps(allowed).encode())) == allowed
    assert session_start_body(b"") == b"{}"
    assert json.loads(session_start_body(b'{"variables":null}')) == {"variables": None}  # the API says what is wrong


@pytest.mark.parametrize(
    ("body", "message"),
    [
        (b'{"draft_workflow":true}', "draft_workflow can't be set from the app"),
        (b'{"variables":{"secret__key":"x"}}', "variables.secret__key can't be set from the app"),
        # A variable may say who the user is: the app sets none unless APP_VARIABLES lists it.
        (b'{"variables":{"user_id":"someone-else"}}', "variables.user_id can't be set from the app"),
        # The API fills placeholders with the agent's own values, and the app sees the result.
        (b'{"first_message":{"type":"text","text":"Hi {{ plan }}"}}', "{{ }} placeholders can't be set from the app"),
        (
            rb'{"first_message":{"type":"text","text":"Hi \u007b{plan}}"}}',
            "{{ }} placeholders can't be set from the app",
        ),
        (
            b'{"client_tools":[{"name":"a","parameters":[{"name":"b","value":"{{plan}}"}]}]}',
            "{{ }} placeholders can't be set from the app",
        ),
        (b"[1]", "The request body must be a JSON object"),
        (b"null", "The request body must be a JSON object"),
        (b"{", "The request body must be a JSON object"),
    ],
)
def test_a_start_body_apps_may_not_send_is_refused(body: bytes, message: str) -> None:
    with pytest.raises(StartRefused) as refused:
        session_start_body(body)
    assert str(refused.value) == message


@pytest.mark.parametrize(
    ("text", "allowed"),
    [
        ("Hi {{ name }} and {{name}}", True),
        # A default is filled in as it is, so it could complete another placeholder.
        ('Hi {{ name | default: "{" }}{ plan }}', False),
        (r'Hi {{ name | default: "{\{ plan }}" }}', False),
        ("Hi {{{ name }}", False),
        ("Hi {{ name }} on {{ plan }}", False),
    ],
)
def test_an_app_may_use_a_listed_variable_in_its_plain_form_only(
    monkeypatch: pytest.MonkeyPatch, text: str, allowed: bool
) -> None:
    monkeypatch.setattr("echonova_proxy.routes.APP_VARIABLES", frozenset({"name"}))
    body = json.dumps({"first_message": {"type": "text", "text": text}}).encode()
    if allowed:
        assert json.loads(session_start_body(body)) == json.loads(body)
    else:
        with pytest.raises(StartRefused):
            session_start_body(body)


def test_a_session_list_is_read_only_in_the_shape_the_api_answers() -> None:
    answer = {"data": [{"id": "ses_1"}], "success": True, "statusCode": 200, "errorMessage": None}
    assert session_list(json.dumps(answer).encode()) == (answer, [{"id": "ses_1"}])
    for body in (b"", b"not json", b"[]", b'{"data":null}', b'{"data":{"id":"ses_1"}}', b'"ses_1"'):
        assert session_list(body) is None, body
