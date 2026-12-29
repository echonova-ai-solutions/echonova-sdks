"""EchoNova and AsyncEchoNova expose the same surface with the same parameters."""

from __future__ import annotations

import inspect
from typing import Any

import pytest

from echonova import AsyncEchoNova, EchoNova

KEY = "ek_REDACTED0parity0test0key00000"


def public_members(obj: Any) -> dict[str, Any]:
    return {name: getattr(obj, name) for name in dir(obj) if not name.startswith("_")}


def walk(sync_obj: Any, async_obj: Any, path: str) -> list[str]:
    checked = []
    sync_members, async_members = public_members(sync_obj), public_members(async_obj)
    assert set(sync_members) == set(async_members), path
    for name, member in sync_members.items():
        other = async_members[name]
        where = f"{path}.{name}"
        if inspect.ismethod(member):
            sync_sig, async_sig = inspect.signature(member), inspect.signature(other)
            assert list(sync_sig.parameters) == list(async_sig.parameters), where
            for param in sync_sig.parameters:
                assert sync_sig.parameters[param].default == async_sig.parameters[param].default, f"{where}({param})"
                assert sync_sig.parameters[param].kind == async_sig.parameters[param].kind, f"{where}({param})"
            checked.append(where)
        elif type(member).__module__.startswith("echonova.resources"):
            checked += walk(member, other, where)
    return checked


def test_same_resources_methods_and_parameters() -> None:
    sync_client, async_client = EchoNova(api_key=KEY), AsyncEchoNova(api_key=KEY)
    checked = walk(sync_client, async_client, "client")
    for expected in [
        "client.text_to_speech.generate",
        "client.text_to_speech.create_stream_token",
        "client.speech_to_text.create_stream_token",
        "client.text_to_speech.voices.list",
        "client.text_to_speech.jobs.find_candidates",
        "client.speech_to_text.jobs.export",
        "client.sound_cleaning.jobs.download",
        "client.widgets.create_ticket",
        "client.agents.sessions.start",
        "client.agents.sessions.end",
        "client.agents.list",
        "client.agents.get",
        "client.agents.create",
        "client.agents.update",
        "client.agents.compare",
        "client.agents.duplicate",
        "client.agents.archive",
        "client.agents.restore",
        "client.agents.conversations.list",
        "client.agents.conversations.get",
        "client.agents.conversations.transcript",
        "client.agents.conversations.recording",
        "client.agents.test_runs.list",
        "client.agents.test_runs.get",
        "client.agents.knowledge.list",
        "client.agents.knowledge.add_text",
        "client.agents.knowledge.add_web",
        "client.agents.knowledge.set_rag",
        "client.agents.tools.list",
        "client.agents.tools.attach",
        "client.agents.tools.detach",
        "client.agents.tools.set_assignments",
        "client.tools.list",
        "client.tools.get",
        "client.tools.create_webhook",
        "client.tools.create_openapi",
        "client.tools.preview_openapi",
        "client.secrets.list",
        "client.auth_connections.list",
        "client.agents.workflow.get",
        "client.agents.workflow.save_draft",
        "client.agents.workflow.publish",
        "client.agents.workflow.discard",
        "client.agents.workflow.remove",
        "client.agents.client_tools.list",
        "client.agents.client_tools.create",
        "client.agents.client_tools.update",
        "client.agents.client_tools.remove",
        "client.agents.greeting_presets.list",
        "client.agents.greeting_presets.put",
        "client.agents.greeting_presets.remove",
        "client.agents.variables.usage",
        "client.agents.variables.rename",
        "client.agents.widget.get",
        "client.agent_voices.list",
        "client.llm.models",
        "client.llm.estimate",
        "client.download",
        "client.with_options",
    ]:
        assert expected in checked


def test_same_raw_response_surface() -> None:
    sync_raw, async_raw = EchoNova(api_key=KEY).with_raw_response, AsyncEchoNova(api_key=KEY).with_raw_response

    def names(obj: Any, prefix: str = "") -> set[str]:
        found = set()
        for name, member in vars(obj).items():
            if callable(member):
                found.add(prefix + name)
            else:
                found |= names(member, f"{prefix}{name}.")
        return found

    assert names(sync_raw) == names(async_raw)
    assert "text_to_speech.jobs.list" in names(sync_raw)
    assert {"text_to_speech.create_stream_token", "speech_to_text.create_stream_token"} <= names(sync_raw)
    assert {f"agents.sessions.{name}" for name in ("start", "list", "get", "end")} <= names(sync_raw)
    assert {f"agents.conversations.{n}" for n in ("list", "get", "transcript", "recording")} <= names(sync_raw)
    assert {f"agents.test_runs.{n}" for n in ("list", "get")} <= names(sync_raw)
    management = ("list", "get", "create", "update", "compare", "duplicate", "archive", "restore")
    assert {f"agents.{name}" for name in management} <= names(sync_raw)
    assert {f"agents.knowledge.{n}" for n in ("list", "add_text", "add_web", "set_rag")} <= names(sync_raw)
    assert {f"agents.tools.{n}" for n in ("list", "attach", "detach", "set_assignments")} <= names(sync_raw)
    workspace_tools = ("list", "get", "create_webhook", "create_openapi", "preview_openapi")
    assert {f"tools.{n}" for n in workspace_tools} <= names(sync_raw)
    assert {"secrets.list", "auth_connections.list"} <= names(sync_raw)
    workflow = ("get", "save_draft", "publish", "discard", "remove")
    assert {f"agents.workflow.{n}" for n in workflow} <= names(sync_raw)
    assert {f"agents.client_tools.{n}" for n in ("list", "create", "update", "remove")} <= names(sync_raw)
    assert {f"agents.greeting_presets.{n}" for n in ("list", "put", "remove")} <= names(sync_raw)
    assert {"agents.variables.usage", "agents.variables.rename"} <= names(sync_raw)
    assert {"agents.widget.get", "agent_voices.list", "llm.models", "llm.estimate"} <= names(sync_raw)


@pytest.mark.parametrize("name", ["_ws_base_url", "_user_agent", "_auth_headers", "_async_auth_headers"])
def test_streaming_hooks_exist_on_both(name: str) -> None:
    assert hasattr(EchoNova(api_key=KEY), name)
    assert hasattr(AsyncEchoNova(api_key=KEY), name)
