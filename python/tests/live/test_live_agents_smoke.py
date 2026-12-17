"""Laptop smoke test for agent management: one round trip that writes, then archives its own agent.

Not part of the nightly run. It needs ``ECHONOVA_SMOKE=1``, ``ECHONOVA_API_KEY`` and
``ECHONOVA_BASE_URL`` (a test environment), and is run on purpose::

    cd python && ECHONOVA_SMOKE=1 ECHONOVA_API_KEY=... ECHONOVA_BASE_URL=... uv run pytest -m smoke

It never adds a web source. The agent is archived at the end; the workspace tool can't be
deleted through the API, so it stays (named ``sdk-smoke-<hex>``).
"""

from __future__ import annotations

import secrets

import pytest
from live_support import KEY_ENV, env, note

from echonova import EchoNova, EchoNovaError
from echonova.types.agent_models import (
    Agent,
    AgentToolList,
    AgentWidgetSettings,
    ClientToolDefinition,
    GreetingPreset,
    KnowledgeItem,
    Tool,
    VariableUsage,
    Workflow,
)

pytestmark = [pytest.mark.live, pytest.mark.smoke]

SMOKE_ENV = "ECHONOVA_SMOKE"
BASE_URL_ENV = "ECHONOVA_BASE_URL"


def test_agent_management_round_trip() -> None:
    if env(SMOKE_ENV) != "1":
        pytest.skip(f"{SMOKE_ENV}=1 is not set: the smoke test writes to the workspace")
    key, base_url = env(KEY_ENV), env(BASE_URL_ENV)
    if key is None or base_url is None:
        pytest.skip(f"{KEY_ENV} and {BASE_URL_ENV} must both be set for the smoke test")

    tag = secrets.token_hex(4)
    name = f"sdk-smoke-{tag}"
    with EchoNova(api_key=key, base_url=base_url) as client:
        voices = client.agent_voices.list(limit=1).items
        models = client.llm.models()
        if not voices:
            pytest.fail("the workspace has no agent voices to create the smoke agent with", pytrace=False)
        if not models:
            pytest.fail("llm.models() returned no models to create the smoke agent with", pytrace=False)
        voice, model = voices[0], models[0]
        assert voice.id
        assert model.model

        agent = client.agents.create(
            name=name,
            system_prompt="You are a test agent. Answer in one short sentence.",
            voices=[{"voice_id": voice.id, "language": voice.language or "en", "is_default": True}],
            llm_model=model.model,
        )
        assert isinstance(agent, Agent)
        assert agent.name == name
        agent_id = agent.id
        note("smoke: created", agent=name)
        try:
            updated = client.agents.update(agent_id, description="SDK smoke test, safe to delete")
            assert isinstance(updated, Agent)
            assert updated.id == agent_id
            assert updated.description == "SDK smoke test, safe to delete"

            source = client.agents.knowledge.add_text(agent_id, name=name, content="The smoke test line.")
            assert isinstance(source, KnowledgeItem)
            assert source.id
            listed = client.agents.knowledge.list(agent_id)
            assert source.id in [item.id for item in listed]

            tool = client.tools.create_webhook(
                name=name,
                webhook={"target": {"url": "https://example.com/hook", "method": "POST"}},
            )
            assert isinstance(tool, Tool)
            assert tool.name == name

            attached = client.agents.tools.attach(agent_id, [tool.id])
            assert isinstance(attached, AgentToolList)
            assert tool.id in [item.id for item in attached.attached or ()]

            client_tools = client.agents.client_tools.create(
                agent_id,
                name=f"smoke_{tag}",
                description="Shows a message in the app",
                parameters=[{"name": "message", "type": "string", "required": True}],
            )
            assert f"smoke_{tag}" in [item.name for item in client_tools]
            assert all(isinstance(item, ClientToolDefinition) for item in client_tools)

            presets = client.agents.greeting_presets.put(
                agent_id, "smoke", texts={"en": "Hello from the smoke test"}, is_default=True
            )
            assert "smoke" in [item.key for item in presets]
            assert all(isinstance(item, GreetingPreset) for item in presets)

            workflow = client.agents.workflow.get(agent_id)
            assert isinstance(workflow, Workflow)
            assert workflow.revision is not None
            document = workflow.document or {"workflow": {"nodes": {}, "edges": {}}, "dynamic_variables": {}}
            saved = client.agents.workflow.save_draft(agent_id, document, revision=workflow.revision)
            assert isinstance(saved, Workflow)
            discarded = client.agents.workflow.discard(agent_id)
            assert isinstance(discarded, Workflow)

            usage = client.agents.variables.usage(agent_id)
            assert all(isinstance(item, VariableUsage) for item in usage)

            widget = client.agents.widget.get(agent_id)
            assert widget is None or isinstance(widget, AgentWidgetSettings)
            note("smoke: round trip done", agent=name, tool=name)
        finally:
            try:
                archived = client.agents.archive(agent_id)
                note("smoke: archived", agent=name, status=archived.status)
            except EchoNovaError as error:
                # Python chains this onto the test's own failure, which stays in the report, so nothing is hidden.
                note("smoke: COULD NOT ARCHIVE, remove by hand", agent=name, error=type(error).__name__)
                raise
