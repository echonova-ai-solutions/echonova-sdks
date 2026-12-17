"""Agent management: the request-body helper, agent IDs or objects, and the behaviour the request tables can't show."""

from __future__ import annotations

import asyncio
import dataclasses
import importlib.util
import json
from datetime import UTC, datetime, timedelta, timezone
from pathlib import Path
from types import SimpleNamespace
from typing import Any

import httpx
import pytest

from _support import Recorder, fail, load_mapping, make_async_client, make_client, ok
from echonova import APIConnectionError, AsyncPage, ConflictError, InvalidRequestError, Page, UsageError, types
from echonova import _operations as ops
from echonova.resources._base import agent_id_of, api_body

AGENT_ID = "agt_0000000000000000000000a1"


# --- api_body -------------------------------------------------------------------------------------


def test_api_body_converts_nested_keys_to_camel_case() -> None:
    body = api_body(
        {
            "system_prompt": "Be brief.",
            "settings": {"record_calls": True, "working_hours": {"enabled": True, "start_minute": 540}},
        }
    )
    assert body == {
        "systemPrompt": "Be brief.",
        "settings": {"recordCalls": True, "workingHours": {"enabled": True, "startMinute": 540}},
    }


def test_api_body_converts_every_dict_in_a_list() -> None:
    body = api_body({"voices": [{"voice_id": "v1", "is_default": True}, {"voice_id": "v2", "num_steps": 32}]})
    assert body == {"voices": [{"voiceId": "v1", "isDefault": True}, {"voiceId": "v2", "numSteps": 32}]}


def test_api_body_keeps_plain_lists_and_names_without_underscores() -> None:
    body = api_body({"name": "Sales", "db_tools": {"resource_ids": ["db_1", "db_2"], "top_k": 3}})
    assert body == {"name": "Sales", "dbTools": {"resourceIds": ["db_1", "db_2"], "topK": 3}}


def test_api_body_drops_an_unset_top_level_argument() -> None:
    assert api_body({"name": "Sales", "description": None, "first_message": None}) == {"name": "Sales"}


def test_api_body_sends_a_nested_none_as_null() -> None:
    body = api_body(
        {
            "settings": {"limits": {"concurrency_limit": None, "daily_limit": 100}},
            "variables": [{"name": "tier", "default": None}],
        }
    )
    assert body == {
        "settings": {"limits": {"concurrencyLimit": None, "dailyLimit": 100}},
        "variables": [{"name": "tier", "default": None}],
    }
    assert json.dumps(body["settings"]) == '{"limits": {"concurrencyLimit": null, "dailyLimit": 100}}'


def test_api_body_free_form_maps_stay_untouched_with_nulls() -> None:
    headers = {"x_custom_header": None, "X-Trace": "1"}
    body = api_body({"headers": headers, "timeout": None}, keep_as_is=frozenset({"headers"}))
    assert body == {"headers": headers}


def test_api_body_leaves_free_form_maps_untouched() -> None:
    headers = {"x_custom_header": "1", "Authorization_Token": "{{ secret__crm }}"}
    body = api_body({"tool_name": "crm", "headers": headers}, keep_as_is=frozenset({"headers"}))
    assert body == {"toolName": "crm", "headers": headers}


def test_api_body_leaves_free_form_maps_untouched_when_nested() -> None:
    body = api_body(
        {"presets": [{"is_default": True, "texts": {"ar_eg": "اهلا", "en": "Hi"}}]}, keep_as_is=frozenset({"texts"})
    )
    assert body == {"presets": [{"isDefault": True, "texts": {"ar_eg": "اهلا", "en": "Hi"}}]}


def test_api_body_keep_as_is_matches_the_snake_or_camel_name() -> None:
    headers = {"x_custom_header": "1"}
    assert api_body({"extra_headers": headers}, keep_as_is=frozenset({"extraHeaders"})) == {"extraHeaders": headers}
    assert api_body({"extra_headers": headers}, keep_as_is=frozenset({"extra_headers"})) == {"extraHeaders": headers}


@pytest.mark.parametrize("params", [{1: "x"}, {"settings": {None: True}}, {"voices": [{("a",): 1}]}])
def test_api_body_refuses_a_key_that_is_not_a_string(params: Any) -> None:
    with pytest.raises(UsageError, match="must be strings"):
        api_body(params)


def test_api_body_names_match_the_mapping() -> None:
    """snake -> camel gives back the API name of every camelCase JSON parameter in the mapping.

    The sessions and widget bodies are snake_case on the wire and don't go through ``api_body``.
    A name the mapping renames for one operation (PARAM_RENAMES) is mapped by its resource instead.
    """
    build_mapping = _load_build_mapping()
    for op_id, entry in load_mapping()["operations"].items():
        for param in entry.get("params", []):
            if param["in"] != "json":
                continue
            renamed = build_mapping.PARAM_RENAMES.get((op_id, "json", param["api"]))
            if renamed is not None:  # a declared per-operation rename, e.g. body ``name`` -> ``new_name``
                assert param["python"] == renamed["python"], param
                continue
            assert param["python"] == build_mapping.snake(param["api"]), param
            if "_" not in param["api"]:
                assert list(api_body({param["python"]: 1})) == [param["api"]], param


def _load_build_mapping() -> Any:
    """tools/build_mapping.py by path: it is the source of the mapping's names, and not a package."""
    path = Path(__file__).resolve().parents[2] / "tools" / "build_mapping.py"
    spec = importlib.util.spec_from_file_location("build_mapping", path)
    assert spec is not None
    assert spec.loader is not None
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


# --- Agent IDs or objects -------------------------------------------------------------------------


def test_agent_id_of_takes_an_id_or_an_agent() -> None:
    assert agent_id_of(f" {AGENT_ID} ") == AGENT_ID
    assert agent_id_of(types.Agent._from_json({"id": AGENT_ID})) == AGENT_ID
    assert agent_id_of(types.AgentSummary._from_json({"id": AGENT_ID})) == AGENT_ID


@pytest.mark.parametrize("value", ["", "   ", None, 42, object()])
def test_agent_id_of_refuses_a_missing_id(value: Any) -> None:
    with pytest.raises(UsageError, match="agent"):
        agent_id_of(value)


# --- compare --------------------------------------------------------------------------------------


def _agent_response(request: httpx.Request) -> httpx.Response:
    return ok({"agents": [], "overview": {}})


def test_compare_sends_ids_comma_separated_and_takes_agents() -> None:
    recorder = Recorder(_agent_response)
    agent = types.Agent._from_json({"id": "agt_b"})
    make_client(recorder).agents.compare(["agt_a", agent])
    assert recorder.last.url.params["ids"] == "agt_a,agt_b"


def test_compare_refuses_a_bare_string() -> None:
    recorder = Recorder(_agent_response)
    with pytest.raises(UsageError, match="list"):
        make_client(recorder).agents.compare("agt_a,agt_b")
    assert recorder.requests == []


def test_comparison_overview_is_keyed_by_agent_id() -> None:
    comparison = types.AgentComparison._from_json(
        {
            "agents": [{"id": "agt_a", "name": "Sales"}],
            "overview": {"agt_a": {"voiceCalls": 12, "resolvedPct": None, "replyP50Ms": 820}},
        }
    )
    assert comparison.agents is not None
    assert comparison.agents[0].name == "Sales"
    assert comparison.overview is not None
    assert comparison.overview["agt_a"].voice_calls == 12
    assert comparison.overview["agt_a"].resolved_pct is None
    assert comparison.to_dict()["overview"]["agt_a"]["reply_p50_ms"] == 820


# --- list paging ----------------------------------------------------------------------------------


def _two_pages(request: httpx.Request) -> httpx.Response:
    offset = int(request.url.params.get("offset", "0"))
    items = [{"id": f"agt_{offset + n}", "name": "Sales"} for n in range(2 if offset == 0 else 1)]
    return ok({"items": items, "total": 3})


def _expected_paging(recorder: Recorder) -> None:
    assert [dict(r.url.params) for r in recorder.requests] == [
        {"limit": "2", "status": "archived", "q": "sales"},
        {"offset": "2", "limit": "2", "status": "archived", "q": "sales"},
    ]


def test_list_pages_keep_status_and_q() -> None:
    recorder = Recorder(_two_pages)
    page = make_client(recorder).agents.list(limit=2, status="archived", q="sales")
    assert isinstance(page, Page)
    assert [agent.id for agent in page] == ["agt_0", "agt_1", "agt_2"]
    _expected_paging(recorder)


def test_async_list_pages_keep_status_and_q() -> None:
    recorder = Recorder(_two_pages)
    client = make_async_client(recorder)

    async def run() -> list[str]:
        page = await client.agents.list(limit=2, status="archived", q="sales")
        assert isinstance(page, AsyncPage)
        return [agent.id async for agent in page]

    assert asyncio.run(run()) == ["agt_0", "agt_1", "agt_2"]
    _expected_paging(recorder)


# --- sessions take an agent object too ------------------------------------------------------------


def _session_response(request: httpx.Request) -> httpx.Response:
    if request.method == "GET" and request.url.path.endswith(("/sessions", "/transcript", "/test-runs")):
        return ok([])
    return ok({"id": "ses_1", "status": "active", "token": "room-token"})


def test_sessions_accept_an_agent_object() -> None:
    recorder = Recorder(_session_response)
    client = make_client(recorder)
    agent = types.Agent._from_json({"id": AGENT_ID})
    client.agents.sessions.start(agent)
    client.agents.sessions.list(agent)
    client.agents.sessions.get(agent, "ses_1")
    client.agents.sessions.end(agent, "ses_1")
    assert [r.url.path for r in recorder.requests] == [
        f"/v1/agents/{AGENT_ID}/sessions",
        f"/v1/agents/{AGENT_ID}/sessions",
        f"/v1/agents/{AGENT_ID}/sessions/ses_1",
        f"/v1/agents/{AGENT_ID}/sessions/ses_1/end",
    ]


def test_async_sessions_accept_an_agent_object() -> None:
    recorder = Recorder(_session_response)
    client = make_async_client(recorder)
    agent = types.AgentSummary._from_json({"id": AGENT_ID})

    async def run() -> None:
        await client.agents.sessions.start(agent)
        await client.agents.sessions.end(agent, "ses_1")

    asyncio.run(run())
    assert [r.url.path for r in recorder.requests] == [
        f"/v1/agents/{AGENT_ID}/sessions",
        f"/v1/agents/{AGENT_ID}/sessions/ses_1/end",
    ]


# --- cross-cutting: ids, escaping, retries, idempotency keys ---------------------------------------

# Every management method that takes an agent. Each later slice adds its methods to this list.
AGENT_METHODS: list[tuple[str, Any]] = [
    ("agents.get", lambda c, a: c.agents.get(a)),
    ("agents.update", lambda c, a: c.agents.update(a, name="Sales")),
    ("agents.duplicate", lambda c, a: c.agents.duplicate(a)),
    ("agents.archive", lambda c, a: c.agents.archive(a)),
    ("agents.restore", lambda c, a: c.agents.restore(a)),
    ("agents.compare", lambda c, a: c.agents.compare([a, "agt_2"])),
    ("agents.sessions.start", lambda c, a: c.agents.sessions.start(a)),
    ("agents.sessions.list", lambda c, a: c.agents.sessions.list(a)),
    ("agents.sessions.get", lambda c, a: c.agents.sessions.get(a, "ses_1")),
    ("agents.sessions.end", lambda c, a: c.agents.sessions.end(a, "ses_1")),
    ("agents.conversations.list", lambda c, a: c.agents.conversations.list(a)),
    ("agents.conversations.get", lambda c, a: c.agents.conversations.get(a, "ses_1")),
    ("agents.conversations.transcript", lambda c, a: c.agents.conversations.transcript(a, "ses_1")),
    ("agents.conversations.recording", lambda c, a: c.agents.conversations.recording(a, "ses_1")),
    ("agents.test_runs.list", lambda c, a: c.agents.test_runs.list(a)),
    ("agents.test_runs.get", lambda c, a: c.agents.test_runs.get(a, "run_1")),
    ("agents.knowledge.list", lambda c, a: c.agents.knowledge.list(a)),
    ("agents.knowledge.add_text", lambda c, a: c.agents.knowledge.add_text(a, name="Hours", content="9 to 5")),
    ("agents.knowledge.add_web", lambda c, a: c.agents.knowledge.add_web(a, url="https://example.com/faq")),
    ("agents.knowledge.set_rag", lambda c, a: c.agents.knowledge.set_rag(a, enabled=True)),
    ("agents.tools.list", lambda c, a: c.agents.tools.list(a)),
    ("agents.tools.attach", lambda c, a: c.agents.tools.attach(a, ["tl_1"])),
    ("agents.tools.detach", lambda c, a: c.agents.tools.detach(a, ["tl_1"])),
    ("agents.tools.set_assignments", lambda c, a: c.agents.tools.set_assignments(a, "tl_1", [])),
    ("agents.workflow.get", lambda c, a: c.agents.workflow.get(a)),
    ("agents.workflow.save_draft", lambda c, a: c.agents.workflow.save_draft(a, {"workflow": {}}, revision=2)),
    ("agents.workflow.publish", lambda c, a: c.agents.workflow.publish(a, revision=2)),
    ("agents.workflow.discard", lambda c, a: c.agents.workflow.discard(a)),
    ("agents.workflow.remove", lambda c, a: c.agents.workflow.remove(a)),
    ("agents.client_tools.list", lambda c, a: c.agents.client_tools.list(a)),
    (
        "agents.client_tools.create",
        lambda c, a: c.agents.client_tools.create(a, name="open_cart", description="Opens it", parameters=[]),
    ),
    ("agents.client_tools.update", lambda c, a: c.agents.client_tools.update(a, "open_cart", description="x")),
    ("agents.client_tools.remove", lambda c, a: c.agents.client_tools.remove(a, "open_cart")),
    ("agents.greeting_presets.list", lambda c, a: c.agents.greeting_presets.list(a)),
    ("agents.greeting_presets.put", lambda c, a: c.agents.greeting_presets.put(a, "vip", texts={"en": "Hi"})),
    ("agents.greeting_presets.remove", lambda c, a: c.agents.greeting_presets.remove(a, "vip")),
    ("agents.variables.usage", lambda c, a: c.agents.variables.usage(a)),
    ("agents.variables.rename", lambda c, a: c.agents.variables.rename(a, "customer_name", to="caller_name")),
    ("agents.widget.get", lambda c, a: c.agents.widget.get(a)),
]


def _any_response(request: httpx.Request) -> httpx.Response:
    if request.method == "GET" and request.url.path.endswith(("/sessions", "/transcript", "/test-runs", "/knowledge")):
        return ok([])
    if any(part in request.url.path for part in ("/client-tools", "/greeting-presets", "/variable-usage")):
        return ok([])  # whole-list answers, after every change too
    return ok(
        {
            "id": "agt_1",
            "items": [],
            "total": 0,
            "agents": [],
            "overview": {},
            "token": "t",
            "status": "active",
            "url": "u",
        }
    )


@pytest.mark.parametrize(("name", "call"), AGENT_METHODS, ids=[name for name, _ in AGENT_METHODS])
def test_agent_objects_are_accepted_wherever_an_id_is(name: str, call: Any) -> None:
    by_id, by_object = Recorder(_any_response), Recorder(_any_response)
    call(make_client(by_id), "agt_1")
    call(make_client(by_object), SimpleNamespace(id="agt_1"))
    assert len(by_id.requests) == 1
    assert by_object.last.method == by_id.last.method
    assert by_object.last.url == by_id.last.url
    assert by_object.last.content == by_id.last.content


def test_management_path_parameters_are_escaped() -> None:
    recorder = Recorder(_any_response)
    make_client(recorder).agents.get("../x")
    assert recorder.last.url.raw_path == b"/v1/agents/..%2Fx"
    make_client(recorder).agents.update(" a/b c ", name="Sales")
    assert recorder.last.url.raw_path == b"/v1/agents/a%2Fb%20c"


def test_update_is_not_retried_after_a_lost_reply() -> None:
    def lost_reply(request: httpx.Request) -> httpx.Response:
        raise httpx.ReadError("reply lost", request=request)

    recorder = Recorder(lost_reply)
    with pytest.raises(APIConnectionError) as info:
        make_client(recorder).agents.update("agt_1", name="Sales")
    assert [(r.method, r.url.path) for r in recorder.requests] == [("PATCH", "/v1/agents/agt_1")]
    assert info.value.may_have_executed
    assert "read it back before sending it again" in str(info.value)
    assert "charged" not in str(info.value)


def test_only_the_four_creates_send_an_idempotency_key() -> None:
    """The four creates of ADR 0014 send a key; no other management operation does."""
    expected = {"agents.create", "agents.duplicate", "tools.create_webhook", "tools.create_openapi"}
    by_name = {op.name: op for op in ops.ALL}
    assert expected <= by_name.keys()
    management = [
        op
        for op in ops.ALL
        if op.name.split(".")[0] in {"agents", "tools", "secrets", "auth_connections"}
        and not op.name.startswith("agents.sessions.")  # sessions predate management and keep their own key
    ]
    assert {op.name for op in management if op.idempotency_key} == expected


# --- conversations and test runs -------------------------------------------------------------------


def test_transcript_passes_limit_and_before_through() -> None:
    recorder = Recorder(lambda request: ok([{"id": "msg_8", "text": "Hi"}]))
    messages = make_client(recorder).agents.conversations.transcript(
        AGENT_ID, "ses_1", limit=50, before="2026-11-02T10:00:00.000Z"
    )
    assert dict(recorder.last.url.params) == {"limit": "50", "before": "2026-11-02T10:00:00.000Z"}
    assert recorder.last.url.path == f"/v1/agents/{AGENT_ID}/conversations/ses_1/transcript"
    assert isinstance(messages, list)
    assert messages[0].text == "Hi"


def test_transcript_before_accepts_an_aware_datetime_only() -> None:
    recorder = Recorder(lambda request: ok([]))
    when = datetime(2026, 11, 2, 10, 0, tzinfo=timezone(timedelta(hours=4)))
    make_client(recorder).agents.conversations.transcript(AGENT_ID, "ses_1", before=when)
    assert dict(recorder.last.url.params) == {"before": "2026-11-02T10:00:00+04:00"}
    count = len(recorder.requests)
    with pytest.raises(UsageError, match="time zone"):
        make_client(recorder).agents.conversations.transcript(AGENT_ID, "ses_1", before=datetime(2026, 11, 2, 10, 0))
    assert len(recorder.requests) == count


def test_transcript_sends_no_query_when_none_is_set() -> None:
    recorder = Recorder(lambda request: ok([]))
    make_client(recorder).agents.conversations.transcript(AGENT_ID, "ses_1")
    assert dict(recorder.last.url.params) == {}


def test_recording_link_is_kept_out_of_repr() -> None:
    link = types.RecordingLink._from_json(
        {"url": "https://storage.example.com/r.wav?sig=do-not-print", "expiresAt": "2026-11-02T10:15:00Z"}
    )
    assert link.url.endswith("sig=do-not-print")
    assert "do-not-print" not in repr(link)
    assert "do-not-print" not in str(link)
    assert ops.AGENT_CONVERSATIONS_RECORDING.secret_response


def test_session_and_test_run_ids_are_validated_and_escaped() -> None:
    recorder = Recorder(lambda request: ok({"id": "x"}))
    make_client(recorder).agents.conversations.get(AGENT_ID, " a/b ")
    assert recorder.last.url.raw_path == f"/v1/agents/{AGENT_ID}/conversations/a%2Fb".encode()
    make_client(recorder).agents.test_runs.get(AGENT_ID, "../x")
    assert recorder.last.url.raw_path == f"/v1/agents/{AGENT_ID}/test-runs/..%2Fx".encode()
    count = len(recorder.requests)
    with pytest.raises(UsageError):
        make_client(recorder).agents.conversations.transcript(AGENT_ID, "  ")
    with pytest.raises(UsageError):
        make_client(recorder).agents.test_runs.get(AGENT_ID, "")
    assert len(recorder.requests) == count


def test_conversations_page_continues_through_the_next_pages() -> None:
    def pages(request: httpx.Request) -> httpx.Response:
        offset = int(request.url.params.get("offset", "0"))
        return ok({"items": [{"id": f"c_{offset + n}"} for n in range(2 if offset == 0 else 1)], "total": 3})

    recorder = Recorder(pages)
    page = make_client(recorder).agents.conversations.list(AGENT_ID, limit=2)
    assert isinstance(page, Page)
    assert [c.id for c in page] == ["c_0", "c_1", "c_2"]
    assert [dict(r.url.params) for r in recorder.requests] == [{"limit": "2"}, {"offset": "2", "limit": "2"}]


def test_async_conversations_page_and_transcript() -> None:
    def respond(request: httpx.Request) -> httpx.Response:
        if request.url.path.endswith("/transcript"):
            return ok([{"id": "msg_1"}])
        return ok({"items": [{"id": "c_0"}], "total": 1})

    async def run() -> None:
        client = make_async_client(Recorder(respond))
        page = await client.agents.conversations.list(AGENT_ID)
        assert isinstance(page, AsyncPage)
        assert [c.id async for c in page] == ["c_0"]
        messages = await client.agents.conversations.transcript(AGENT_ID, "ses_1", limit=1)
        assert [m.id for m in messages] == ["msg_1"]

    asyncio.run(run())


def test_test_run_detail_parses_messages() -> None:
    run = types.TestRunDetail._from_json(
        {"id": "run_1", "kind": "chat", "status": "passed", "turns": 2, "messages": [{"id": "m1", "text": "Hi"}]}
    )
    assert run.status == "passed"
    assert run.messages is not None
    assert run.messages[0].text == "Hi"


# --- knowledge, tools, secrets and auth connections ------------------------------------------------


def test_secrets_list_models_no_value_field() -> None:
    """The API never returns a secret's value or a connection's credentials: the models have no field for one."""
    items = [{"id": "sec_1", "name": "Orders API key", "createdAt": "2026-11-01T10:00:00.000Z"}]
    recorder = Recorder(lambda request: ok({"items": items, "total": 1}))
    page = make_client(recorder).secrets.list(limit=1)
    assert isinstance(page, Page)
    assert recorder.last.url.path == "/v1/secrets"
    [secret] = list(page)
    assert (secret.id, secret.name) == ("sec_1", "Orders API key")
    assert secret.created_at == datetime(2026, 11, 1, 10, tzinfo=UTC)
    metadata = {"raw", "request_id"}
    assert {f.name for f in dataclasses.fields(types.Secret)} - metadata == {"id", "name", "created_at"}
    connection_fields = {f.name for f in dataclasses.fields(types.AuthConnection)} - metadata
    assert connection_fields == {"id", "name", "type", "created_at"}


def test_attach_and_detach_send_only_tool_ids() -> None:
    recorder = Recorder(lambda request: ok({"system": [], "attached": []}))
    client = make_client(recorder)
    client.agents.tools.attach(AGENT_ID, ("tl_1", "tl_2"))
    client.agents.tools.detach(AGENT_ID, ["tl_3"])
    assert [(r.method, r.url.path) for r in recorder.requests] == [
        ("POST", f"/v1/agents/{AGENT_ID}/tools/attach"),
        ("POST", f"/v1/agents/{AGENT_ID}/tools/detach"),
    ]
    assert [json.loads(r.content) for r in recorder.requests] == [{"toolIds": ["tl_1", "tl_2"]}, {"toolIds": ["tl_3"]}]
    assert all("idempotency-key" not in r.headers for r in recorder.requests)
    with pytest.raises(UsageError, match="list"):
        client.agents.tools.attach(AGENT_ID, "tl_1")  # a bare string would be sent as its letters
    assert len(recorder.requests) == 2


@pytest.mark.parametrize("tool_ids", [["tl_1", 7], [None], [SimpleNamespace(id="tl_1")]])
def test_attach_and_detach_refuse_an_item_that_is_not_a_string(tool_ids: list[Any]) -> None:
    recorder = Recorder(lambda request: ok({"system": [], "attached": []}))
    with pytest.raises(UsageError, match="list of tool IDs"):
        make_client(recorder).agents.tools.attach(AGENT_ID, tool_ids)
    with pytest.raises(UsageError, match="list of tool IDs"):
        make_client(recorder).agents.tools.detach(AGENT_ID, tool_ids)
    with pytest.raises(UsageError, match="list of tool IDs"):
        asyncio.run(make_async_client(recorder).agents.tools.attach(AGENT_ID, tool_ids))
    assert recorder.requests == []


def test_async_attach_returns_the_agent_tools() -> None:
    recorder = Recorder(lambda request: ok({"system": [{"key": "web_search", "enabled": True}], "attached": []}))

    async def run() -> types.AgentToolList:
        return await make_async_client(recorder).agents.tools.attach(AGENT_ID, ["tl_1"])

    listed = asyncio.run(run())
    assert listed.system is not None
    assert listed.system[0].enabled is True
    assert json.loads(recorder.last.content) == {"toolIds": ["tl_1"]}


def test_tool_creates_send_a_fresh_key_each_call_and_a_given_one_overrides() -> None:
    recorder = Recorder(lambda request: ok({"id": "tl_1", "type": "webhook"}))
    client = make_client(recorder)
    webhook: types.WebhookInput = {"target": {"url": "https://api.example.com/ping", "method": "POST"}}
    client.tools.create_webhook(name="Ping", webhook=webhook)
    client.tools.create_webhook(name="Ping", webhook=webhook)
    client.tools.create_openapi(name="Orders", url="https://api.example.com/o.json", base_url_override="https://x.io")
    client.tools.create_webhook(name="Ping", webhook=webhook, idempotency_key="my-key-1")
    keys = [r.headers.get("idempotency-key") for r in recorder.requests]
    assert all(keys[:3])
    assert len(set(keys[:3])) == 3
    assert keys[3] == "my-key-1"


def test_openapi_spec_is_sent_as_given() -> None:
    spec = {"paths": {"/a/{item_id}": {"get": {"operationId": "get_item"}}}, "x_meta": {"owner_team": None}}
    recorder = Recorder(lambda request: ok({"apiTitle": "A", "operations": [], "warnings": []}))
    make_client(recorder).tools.preview_openapi(spec=spec, base_url_override="https://api.example.com")
    assert json.loads(recorder.last.content) == {"spec": spec, "baseUrlOverride": "https://api.example.com"}


def test_workspace_tool_lists_page_through() -> None:
    def pages(request: httpx.Request) -> httpx.Response:
        offset = int(request.url.params.get("offset", "0"))
        return ok(
            {"items": [{"id": f"tl_{offset + n}", "name": "T"} for n in range(2 if offset == 0 else 1)], "total": 3}
        )

    recorder = Recorder(pages)
    page = make_client(recorder).tools.list(limit=2)
    assert [tool.id for tool in page] == ["tl_0", "tl_1", "tl_2"]
    assert [dict(r.url.params) for r in recorder.requests] == [{"limit": "2"}, {"offset": "2", "limit": "2"}]

    async def run() -> list[str]:
        client = make_async_client(Recorder(pages))
        first = await client.auth_connections.list(limit=2)
        assert isinstance(first, AsyncPage)
        return [connection.id async for connection in first]

    assert asyncio.run(run()) == ["tl_0", "tl_1", "tl_2"]


# --- workflow ---------------------------------------------------------------------------------------

WORKFLOW_TEXT = '{"workflow":{"nodes":{"start":{"type":"start"}},"edges":{}},"dynamic_variables":{"name":"أحمد"}}'


def test_workflow_get_parses_the_document_text() -> None:
    recorder = Recorder(lambda request: ok({"document": WORKFLOW_TEXT, "revision": 4, "needsAttention": None}))
    workflow = make_client(recorder).agents.workflow.get(AGENT_ID)
    assert workflow.document == {
        "workflow": {"nodes": {"start": {"type": "start"}}, "edges": {}},
        "dynamic_variables": {"name": "أحمد"},
    }
    assert workflow.raw["document"] == WORKFLOW_TEXT
    assert workflow.revision == 4

    async def run() -> types.Workflow:
        return await make_async_client(recorder).agents.workflow.discard(AGENT_ID)

    assert asyncio.run(run()).document == workflow.document
    empty = make_client(Recorder(lambda request: ok({"document": None, "revision": 0}))).agents.workflow.get(AGENT_ID)
    assert empty.document is None  # the agent has no workflow


@pytest.mark.parametrize("text", ["{not json", "[1, 2]", '"just text"', "42", ""])
def test_workflow_get_tolerates_text_that_is_not_json(text: str) -> None:
    recorder = Recorder(lambda request: ok({"document": text, "revision": 4}))
    workflow = make_client(recorder).agents.workflow.get(AGENT_ID)
    assert workflow.document == {}
    assert workflow.raw["document"] == text
    assert workflow.revision == 4


@pytest.mark.parametrize("document", ['{"workflow":{}}', ["workflow"], None, 3])
def test_save_draft_refuses_a_non_mapping_document(document: Any) -> None:
    recorder = Recorder(lambda request: ok({}))
    with pytest.raises(UsageError, match="document must be a dict"):
        make_client(recorder).agents.workflow.save_draft(AGENT_ID, document, revision=1)
    with pytest.raises(UsageError, match="document must be a dict"):
        asyncio.run(make_async_client(recorder).agents.workflow.save_draft(AGENT_ID, document, revision=1))
    assert recorder.requests == []


def test_save_draft_refuses_a_document_nested_too_deep() -> None:
    deep: Any = {}
    for _ in range(100_000):
        deep = {"a": deep}
    recorder = Recorder(lambda request: ok({}))
    with pytest.raises(UsageError, match="only JSON values"):
        make_client(recorder).agents.workflow.save_draft(AGENT_ID, deep, revision=1)
    with pytest.raises(UsageError, match="only JSON values"):
        asyncio.run(make_async_client(recorder).agents.workflow.save_draft(AGENT_ID, deep, revision=1))
    assert recorder.requests == []


@pytest.mark.parametrize(
    "document",
    [{1: "x"}, {"workflow": {"nodes": [{None: 1}]}}, {"a": {"b": ({True: 1},)}}, {1.5: 2}],
)
def test_save_draft_refuses_keys_that_are_not_strings(document: Any) -> None:
    recorder = Recorder(lambda request: ok({}))
    with pytest.raises(UsageError, match="keys are not all strings"):
        make_client(recorder).agents.workflow.save_draft(AGENT_ID, document, revision=1)
    with pytest.raises(UsageError, match="keys are not all strings"):
        asyncio.run(make_async_client(recorder).agents.workflow.save_draft(AGENT_ID, document, revision=1))
    assert recorder.requests == []


def test_save_draft_refuses_a_document_that_holds_itself() -> None:
    looped_map: dict[str, Any] = {}
    looped_map["x"] = looped_map
    looped_list: list[Any] = []
    looped_list.append(looped_list)
    recorder = Recorder(lambda request: ok({}))
    for document in (looped_map, {"workflow": looped_list}):
        with pytest.raises(UsageError, match="only JSON values"):
            make_client(recorder).agents.workflow.save_draft(AGENT_ID, document, revision=1)
        with pytest.raises(UsageError, match="only JSON values"):
            asyncio.run(make_async_client(recorder).agents.workflow.save_draft(AGENT_ID, document, revision=1))
    assert recorder.requests == []


def test_save_draft_refuses_values_json_cannot_hold() -> None:
    recorder = Recorder(lambda request: ok({}))
    for value in (float("nan"), datetime(2026, 12, 1, tzinfo=UTC)):
        with pytest.raises(UsageError, match="only JSON values"):
            make_client(recorder).agents.workflow.save_draft(AGENT_ID, {"dynamic_variables": {"x": value}}, revision=1)
    assert recorder.requests == []


@pytest.mark.parametrize(
    "call",
    [
        lambda c: c.agents.workflow.save_draft(AGENT_ID, {"workflow": {}}, revision=3),
        lambda c: c.agents.workflow.publish(AGENT_ID, revision=3),
    ],
    ids=["save_draft", "publish"],
)
def test_workflow_conflict_raises_conflict_error(call: Any) -> None:
    recorder = Recorder(lambda request: fail(409, "The workflow was changed elsewhere, reload and try again"))
    with pytest.raises(InvalidRequestError) as info:
        call(make_client(recorder))
    assert type(info.value) is ConflictError
    assert len(recorder.requests) == 1


# --- client tools, greeting presets, variables -----------------------------------------------------

CLIENT_TOOLS = [
    {
        "name": "open_cart",
        "description": "Opens the cart screen in the app",
        "parameters": [
            {"name": "size", "type": "enum", "required": True, "enumValues": ["small", "large"]},
            {"name": "customer_name", "type": "string", "value": "{{ customer_name }}"},
        ],
        "expectsResponse": True,
        "timeoutSeconds": 10,
        "assignments": [{"path": "cart.total", "variable": "cart_total"}],
    }
]


def test_client_tool_changes_answer_with_the_whole_list() -> None:
    recorder = Recorder(lambda request: ok(CLIENT_TOOLS))
    client = make_client(recorder)
    for tools in (
        client.agents.client_tools.list(AGENT_ID),
        client.agents.client_tools.create(AGENT_ID, name="open_cart", description="Opens it", parameters=[]),
        client.agents.client_tools.update(AGENT_ID, "open_cart", timeout_seconds=20),
        client.agents.client_tools.remove(AGENT_ID, "close_cart"),
    ):
        assert isinstance(tools, list)
        tool = tools[0]
        assert isinstance(tool, types.ClientToolDefinition)
        assert (tool.name, tool.expects_response, tool.timeout_seconds) == ("open_cart", True, 10)
        assert tool.parameters is not None
        assert tool.parameters[0].enum_values == ("small", "large")
        assert tool.parameters[1].value == "{{ customer_name }}"
        assert tool.assignments is not None
        assert tool.assignments[0].variable == "cart_total"
        assert tool.raw == CLIENT_TOOLS[0]
    assert [r.method for r in recorder.requests] == ["GET", "POST", "PATCH", "DELETE"]
    assert all("idempotency-key" not in r.headers for r in recorder.requests)


def test_client_tool_update_renames_with_new_name() -> None:
    recorder = Recorder(lambda request: ok([]))
    make_client(recorder).agents.client_tools.update(AGENT_ID, "open_cart", new_name="show_cart")
    assert recorder.last.url.path == f"/v1/agents/{AGENT_ID}/client-tools/open_cart"
    assert json.loads(recorder.last.content) == {"name": "show_cart"}


def test_greeting_presets_send_texts_untouched_and_parse_the_list() -> None:
    presets = [{"key": "vip", "texts": {"ar": "أهلا {{ customer_name }}", "en_gb": "Hi"}, "isDefault": True}]
    recorder = Recorder(lambda request: ok(presets))

    async def run() -> list[types.GreetingPreset]:
        texts = {"ar": "أهلا {{ customer_name }}", "en_gb": "Hi", "fr": None}
        return await make_async_client(recorder).agents.greeting_presets.put(AGENT_ID, "vip", texts=texts)

    result = asyncio.run(run())
    sent = json.loads(recorder.last.content)
    assert sent == {"texts": {"ar": "أهلا {{ customer_name }}", "en_gb": "Hi", "fr": None}}
    assert recorder.last.method == "PUT"
    assert "idempotency-key" not in recorder.last.headers
    assert isinstance(result[0], types.GreetingPreset)
    assert result[0].texts == {"ar": "أهلا {{ customer_name }}", "en_gb": "Hi"}
    assert result[0].is_default is True


def test_greeting_preset_put_is_not_retried_after_a_lost_reply() -> None:
    def lost_reply(request: httpx.Request) -> httpx.Response:
        raise httpx.ReadError("reply lost", request=request)

    recorder = Recorder(lost_reply)
    with pytest.raises(APIConnectionError) as info:
        make_client(recorder).agents.greeting_presets.put(AGENT_ID, "vip", texts={"en": "Hi"})
    assert len(recorder.requests) == 1
    assert info.value.may_have_executed


def test_variable_usage_and_rename() -> None:
    def respond(request: httpx.Request) -> httpx.Response:
        if request.url.path.endswith("/variable-usage"):
            return ok([{"name": "customer_name", "usedIn": ["systemPrompt", "tool:create_booking"]}])
        return ok({"id": AGENT_ID, "name": "Sales"})

    recorder = Recorder(respond)
    client = make_client(recorder)
    usage = client.agents.variables.usage(AGENT_ID)
    assert isinstance(usage[0], types.VariableUsage)
    assert (usage[0].name, usage[0].used_in) == ("customer_name", ("systemPrompt", "tool:create_booking"))
    agent = client.agents.variables.rename(AGENT_ID, "customer_name", to="caller_name")
    assert isinstance(agent, types.Agent)
    assert agent.id == AGENT_ID
    assert json.loads(recorder.last.content) == {"to": "caller_name"}


# --- widget, agent voices, language models ------------------------------------------------------

WIDGET = {
    "publicId": "wdg_a1B2c3D4e5F6",
    "enabled": True,
    "mode": "private",
    "allowedOrigins": ["https://shop.example.com"],
    "look": {"theme": "auto", "position": "end"},
}


def test_widget_get_parses_the_settings_and_gives_none_without_a_widget() -> None:
    widget = make_client(Recorder(lambda request: ok(WIDGET))).agents.widget.get(AGENT_ID)
    assert widget.public_id == "wdg_a1B2c3D4e5F6"
    assert widget.allowed_origins == ("https://shop.example.com",)
    assert widget.look is not None
    assert (widget.look.theme, widget.look.position) == ("auto", "end")
    assert make_client(Recorder(lambda request: ok(None))).agents.widget.get(AGENT_ID) is None
    assert asyncio.run(make_async_client(Recorder(lambda request: ok(None))).agents.widget.get(AGENT_ID)) is None


def test_agent_voices_pages_keep_the_filters_and_the_voice_fields() -> None:
    voice = {
        "id": "v1",
        "name": "huda",
        "displayName": {"en": "Huda", "ar": "هدى"},
        "dialect": "emirati",
        "gender": "female",
        "language": "ar",
        "type": "public",
    }

    def handler(request: httpx.Request) -> httpx.Response:
        return ok({"items": [voice] if request.url.params.get("offset") != "1" else [], "total": 2})

    recorder = Recorder(handler)
    page = make_client(recorder).agent_voices.list(limit=1, dialect="emirati")
    assert page.items[0].display_name is not None
    assert page.items[0].display_name.ar == "هدى"
    assert [v.id for v in page] == ["v1"]
    assert [r.url.params["dialect"] for r in recorder.requests] == ["emirati", "emirati"]


def test_llm_estimate_keeps_unpriced_models_as_none() -> None:
    body = {
        "model": "gpt-4o",
        "creditsPerMinute": None,
        "creditsPerMillionOnYourPlan": None,
        "creditsPerMillionAtCurrentRate": {"input": 10, "output": 40, "cachedInput": None, "cacheWrite": None},
    }
    estimate = make_client(Recorder(lambda request: ok(body))).llm.estimate(model="gpt-4o")
    assert estimate.credits_per_minute is None
    assert estimate.credits_per_million_on_your_plan is None
    assert estimate.credits_per_million_at_current_rate is not None
    assert estimate.credits_per_million_at_current_rate.output == 40
    models = make_client(Recorder(lambda request: ok([{"provider": "openai", "model": "gpt-4o", "label": "GPT-4o"}])))
    assert models.llm.models()[0].label == "GPT-4o"
