"""An agent's client tools, greeting presets and variables (each change answers with the whole list), and its widget."""

from __future__ import annotations

from collections.abc import Mapping, Sequence
from typing import Any

from typing_extensions import Unpack

from .. import _operations as ops
from .._base_client import RequestSpec
from .._response import ApiResponse, async_to_raw_response_wrapper, to_raw_response_wrapper
from ..types.agent_models import Agent, AgentWidgetSettings, ClientToolDefinition, GreetingPreset, VariableUsage
from ..types.agent_params import ToolAssignmentInput
from ..types.params import ClientToolParameter, RequestOptions
from ._base import AgentRef, AsyncResource, SyncResource, _id, agent_id_of, api_body, list_parser, model_parser

__all__ = [
    "AgentClientTools",
    "AgentGreetingPresets",
    "AgentVariables",
    "AgentWidget",
    "AsyncAgentClientTools",
    "AsyncAgentGreetingPresets",
    "AsyncAgentVariables",
    "AsyncAgentWidget",
]

# The resources' own list() hides the built-in in their annotations.
ClientToolDefinitions = list[ClientToolDefinition]
GreetingPresets = list[GreetingPreset]

_TOOLS = list_parser(ClientToolDefinition)
_PRESETS = list_parser(GreetingPreset)
_USAGE = list_parser(VariableUsage)
_KEEP_TEXTS = frozenset({"texts"})  # language -> text: its keys are data, not field names


def _spec(
    op: ops.Operation,
    agent_id: AgentRef,
    options: RequestOptions,
    *,
    body: dict[str, Any] | None = None,
    **path: str,
) -> RequestSpec:
    path_params = {"agentId": agent_id_of(agent_id), **path}
    return RequestSpec(op, path_params=path_params, json=body, options=options)


def _parse_widget(response: ApiResponse) -> AgentWidgetSettings | None:
    """The API answers null for an agent that has no widget yet."""
    if response.data is None:
        return None
    return AgentWidgetSettings._from_json(response.data, request_id=response.request_id)


def _tool_body(
    *,
    name: str | None,
    description: str | None,
    parameters: Sequence[ClientToolParameter] | None,
    expects_response: bool | None,
    timeout_seconds: float | None,
    assignments: Sequence[ToolAssignmentInput] | None,
) -> dict[str, Any]:
    fields = {
        "name": name,
        "description": description,
        "parameters": parameters,
        "expects_response": expects_response,
        "timeout_seconds": timeout_seconds,
        "assignments": assignments,
    }
    return api_body(fields)


def _create_spec(
    agent_id: AgentRef,
    options: RequestOptions,
    *,
    name: str,
    description: str,
    parameters: Sequence[ClientToolParameter],
    expects_response: bool | None,
    timeout_seconds: float | None,
    assignments: Sequence[ToolAssignmentInput] | None,
) -> RequestSpec:
    body = _tool_body(
        name=name,
        description=description,
        parameters=parameters,
        expects_response=expects_response,
        timeout_seconds=timeout_seconds,
        assignments=assignments,
    )
    return _spec(ops.AGENT_CLIENT_TOOLS_CREATE, agent_id, options, body=body)


def _update_spec(
    agent_id: AgentRef,
    name: str,
    options: RequestOptions,
    *,
    new_name: str | None,
    description: str | None,
    parameters: Sequence[ClientToolParameter] | None,
    expects_response: bool | None,
    timeout_seconds: float | None,
    assignments: Sequence[ToolAssignmentInput] | None,
) -> RequestSpec:
    body = _tool_body(
        name=new_name,
        description=description,
        parameters=parameters,
        expects_response=expects_response,
        timeout_seconds=timeout_seconds,
        assignments=assignments,
    )
    return _spec(ops.AGENT_CLIENT_TOOLS_UPDATE, agent_id, options, body=body, name=_id(name, "name"))


def _tool_spec(op: ops.Operation, agent_id: AgentRef, name: str, options: RequestOptions) -> RequestSpec:
    return _spec(op, agent_id, options, name=_id(name, "name"))


def _put_preset_spec(
    agent_id: AgentRef, key: str, texts: Mapping[str, str], is_default: bool | None, options: RequestOptions
) -> RequestSpec:
    body = api_body({"texts": texts, "is_default": is_default}, keep_as_is=_KEEP_TEXTS)
    return _spec(ops.AGENT_GREETING_PRESETS_PUT, agent_id, options, body=body, key=_id(key, "key"))


def _rename_spec(agent_id: AgentRef, name: str, to: str, options: RequestOptions) -> RequestSpec:
    return _spec(ops.AGENT_VARIABLES_RENAME, agent_id, options, body={"to": to}, name=_id(name, "name"))


# --- Sync ---------------------------------------------------------------------------------------


class AgentClientTools(SyncResource):
    def list(self, agent_id: AgentRef, **options: Unpack[RequestOptions]) -> ClientToolDefinitions:
        """The tools your app runs during a call: the agent asks your app over the call's room. Needs agents:read."""
        return self._client._request(_spec(ops.AGENT_CLIENT_TOOLS_LIST, agent_id, options), _TOOLS)

    def create(
        self,
        agent_id: AgentRef,
        *,
        name: str,
        description: str,
        parameters: Sequence[ClientToolParameter],
        expects_response: bool | None = None,
        timeout_seconds: float | None = None,
        assignments: Sequence[ToolAssignmentInput] | None = None,
        **options: Unpack[RequestOptions],
    ) -> ClientToolDefinitions:
        """Add a tool your app runs, and get the agent's whole list of client tools back.

        ``name`` must not be used by another of the agent's tools. ``description`` tells the model
        when to use it. With ``expects_response`` False the agent goes on at once; otherwise it waits
        ``timeout_seconds`` for the answer. ``assignments`` save answer fields into the agent's state
        variables. Needs agents:write, and the key's creator also needs Manage tools. A lost response
        is not retried, because the tool may have been added.
        """
        spec = _create_spec(
            agent_id,
            options,
            name=name,
            description=description,
            parameters=parameters,
            expects_response=expects_response,
            timeout_seconds=timeout_seconds,
            assignments=assignments,
        )
        return self._client._request(spec, _TOOLS)

    def update(
        self,
        agent_id: AgentRef,
        name: str,
        *,
        new_name: str | None = None,
        description: str | None = None,
        parameters: Sequence[ClientToolParameter] | None = None,
        expects_response: bool | None = None,
        timeout_seconds: float | None = None,
        assignments: Sequence[ToolAssignmentInput] | None = None,
        **options: Unpack[RequestOptions],
    ) -> ClientToolDefinitions:
        """Change the client tool ``name``, and get the whole list back. Fields left out keep their value.

        ``new_name`` renames it. Needs agents:write, and the key's creator also needs Manage tools.
        A lost response is not retried, because the change may have been made.
        """
        spec = _update_spec(
            agent_id,
            name,
            options,
            new_name=new_name,
            description=description,
            parameters=parameters,
            expects_response=expects_response,
            timeout_seconds=timeout_seconds,
            assignments=assignments,
        )
        return self._client._request(spec, _TOOLS)

    def remove(self, agent_id: AgentRef, name: str, **options: Unpack[RequestOptions]) -> ClientToolDefinitions:
        """Remove the client tool ``name``, and get the whole list back; calls already running keep theirs.

        Needs agents:write, and the key's creator also needs Manage tools.
        """
        return self._client._request(_tool_spec(ops.AGENT_CLIENT_TOOLS_REMOVE, agent_id, name, options), _TOOLS)


class AgentGreetingPresets(SyncResource):
    def list(self, agent_id: AgentRef, **options: Unpack[RequestOptions]) -> GreetingPresets:
        """The saved opening lines, one text per language, with the default marked. Needs agents:read."""
        return self._client._request(_spec(ops.AGENT_GREETING_PRESETS_LIST, agent_id, options), _PRESETS)

    def put(
        self,
        agent_id: AgentRef,
        key: str,
        *,
        texts: Mapping[str, str],
        is_default: bool | None = None,
        **options: Unpack[RequestOptions],
    ) -> GreetingPresets:
        """Create or replace the preset ``key``, and get the whole list back.

        ``texts`` is the opening line per language, such as ``{"ar": "أهلا {{ customer_name }}"}``,
        sent as given; ``{{ variables }}`` are filled at the start of the call. ``is_default`` uses
        it when a start call names no opening; a new default clears the old one. Start calls name it
        by ``key``. Needs agents:write. A lost response is not retried, because it may have been saved.
        """
        return self._client._request(_put_preset_spec(agent_id, key, texts, is_default, options), _PRESETS)

    def remove(self, agent_id: AgentRef, key: str, **options: Unpack[RequestOptions]) -> GreetingPresets:
        """Remove the preset ``key``, and get the whole list back. Needs agents:write.

        A later start call that names it fails with ``preset_not_found``.
        """
        spec = _spec(ops.AGENT_GREETING_PRESETS_REMOVE, agent_id, options, key=_id(key, "key"))
        return self._client._request(spec, _PRESETS)


class AgentVariables(SyncResource):
    def usage(self, agent_id: AgentRef, **options: Unpack[RequestOptions]) -> list[VariableUsage]:
        """Every declared variable of the agent, with the places that use it. Needs agents:read.

        Read it before ``rename()``: workspace tools are shared, so a rename doesn't change them.
        """
        return self._client._request(_spec(ops.AGENT_VARIABLES_USAGE, agent_id, options), _USAGE)

    def rename(self, agent_id: AgentRef, name: str, *, to: str, **options: Unpack[RequestOptions]) -> Agent:
        """Rename the variable ``name`` to ``to``, and get the agent back.

        Every ``{{ name }}`` in the agent's instructions, openings, client tools and workflow draft is
        rewritten; workspace tools are not (``usage()`` names the ones that use it). An archived agent
        can't be changed. Needs agents:write. A lost response is not retried, because it may have
        been renamed.
        """
        return self._client._request(_rename_spec(agent_id, name, to, options), model_parser(Agent))


class AgentWidget(SyncResource):
    def get(self, agent_id: AgentRef, **options: Unpack[RequestOptions]) -> AgentWidgetSettings | None:
        """The agent's website widget settings, or None when it has no widget yet. Needs agents:read.

        ``public_id`` is what the embed snippet and ``widgets.create_ticket()`` take.
        """
        return self._client._request(_spec(ops.AGENT_WIDGET_GET, agent_id, options), _parse_widget)


# --- Async --------------------------------------------------------------------------------------


class AsyncAgentClientTools(AsyncResource):
    async def list(self, agent_id: AgentRef, **options: Unpack[RequestOptions]) -> ClientToolDefinitions:
        """The tools your app runs during a call: the agent asks your app over the call's room. Needs agents:read."""
        return await self._client._request(_spec(ops.AGENT_CLIENT_TOOLS_LIST, agent_id, options), _TOOLS)

    async def create(
        self,
        agent_id: AgentRef,
        *,
        name: str,
        description: str,
        parameters: Sequence[ClientToolParameter],
        expects_response: bool | None = None,
        timeout_seconds: float | None = None,
        assignments: Sequence[ToolAssignmentInput] | None = None,
        **options: Unpack[RequestOptions],
    ) -> ClientToolDefinitions:
        """Add a tool your app runs, and get the agent's whole list of client tools back.

        ``name`` must not be used by another of the agent's tools. ``description`` tells the model
        when to use it. With ``expects_response`` False the agent goes on at once; otherwise it waits
        ``timeout_seconds`` for the answer. ``assignments`` save answer fields into the agent's state
        variables. Needs agents:write, and the key's creator also needs Manage tools. A lost response
        is not retried, because the tool may have been added.
        """
        spec = _create_spec(
            agent_id,
            options,
            name=name,
            description=description,
            parameters=parameters,
            expects_response=expects_response,
            timeout_seconds=timeout_seconds,
            assignments=assignments,
        )
        return await self._client._request(spec, _TOOLS)

    async def update(
        self,
        agent_id: AgentRef,
        name: str,
        *,
        new_name: str | None = None,
        description: str | None = None,
        parameters: Sequence[ClientToolParameter] | None = None,
        expects_response: bool | None = None,
        timeout_seconds: float | None = None,
        assignments: Sequence[ToolAssignmentInput] | None = None,
        **options: Unpack[RequestOptions],
    ) -> ClientToolDefinitions:
        """Change the client tool ``name``, and get the whole list back. Fields left out keep their value.

        ``new_name`` renames it. Needs agents:write, and the key's creator also needs Manage tools.
        A lost response is not retried, because the change may have been made.
        """
        spec = _update_spec(
            agent_id,
            name,
            options,
            new_name=new_name,
            description=description,
            parameters=parameters,
            expects_response=expects_response,
            timeout_seconds=timeout_seconds,
            assignments=assignments,
        )
        return await self._client._request(spec, _TOOLS)

    async def remove(self, agent_id: AgentRef, name: str, **options: Unpack[RequestOptions]) -> ClientToolDefinitions:
        """Remove the client tool ``name``, and get the whole list back; calls already running keep theirs.

        Needs agents:write, and the key's creator also needs Manage tools.
        """
        spec = _tool_spec(ops.AGENT_CLIENT_TOOLS_REMOVE, agent_id, name, options)
        return await self._client._request(spec, _TOOLS)


class AsyncAgentGreetingPresets(AsyncResource):
    async def list(self, agent_id: AgentRef, **options: Unpack[RequestOptions]) -> GreetingPresets:
        """The saved opening lines, one text per language, with the default marked. Needs agents:read."""
        return await self._client._request(_spec(ops.AGENT_GREETING_PRESETS_LIST, agent_id, options), _PRESETS)

    async def put(
        self,
        agent_id: AgentRef,
        key: str,
        *,
        texts: Mapping[str, str],
        is_default: bool | None = None,
        **options: Unpack[RequestOptions],
    ) -> GreetingPresets:
        """Create or replace the preset ``key``, and get the whole list back.

        ``texts`` is the opening line per language, such as ``{"ar": "أهلا {{ customer_name }}"}``,
        sent as given; ``{{ variables }}`` are filled at the start of the call. ``is_default`` uses
        it when a start call names no opening; a new default clears the old one. Start calls name it
        by ``key``. Needs agents:write. A lost response is not retried, because it may have been saved.
        """
        return await self._client._request(_put_preset_spec(agent_id, key, texts, is_default, options), _PRESETS)

    async def remove(self, agent_id: AgentRef, key: str, **options: Unpack[RequestOptions]) -> GreetingPresets:
        """Remove the preset ``key``, and get the whole list back. Needs agents:write.

        A later start call that names it fails with ``preset_not_found``.
        """
        spec = _spec(ops.AGENT_GREETING_PRESETS_REMOVE, agent_id, options, key=_id(key, "key"))
        return await self._client._request(spec, _PRESETS)


class AsyncAgentVariables(AsyncResource):
    async def usage(self, agent_id: AgentRef, **options: Unpack[RequestOptions]) -> list[VariableUsage]:
        """Every declared variable of the agent, with the places that use it. Needs agents:read.

        Read it before ``rename()``: workspace tools are shared, so a rename doesn't change them.
        """
        spec = _spec(ops.AGENT_VARIABLES_USAGE, agent_id, options)
        return await self._client._request(spec, _USAGE)

    async def rename(self, agent_id: AgentRef, name: str, *, to: str, **options: Unpack[RequestOptions]) -> Agent:
        """Rename the variable ``name`` to ``to``, and get the agent back.

        Every ``{{ name }}`` in the agent's instructions, openings, client tools and workflow draft is
        rewritten; workspace tools are not (``usage()`` names the ones that use it). An archived agent
        can't be changed. Needs agents:write. A lost response is not retried, because it may have
        been renamed.
        """
        return await self._client._request(_rename_spec(agent_id, name, to, options), model_parser(Agent))


class AsyncAgentWidget(AsyncResource):
    async def get(self, agent_id: AgentRef, **options: Unpack[RequestOptions]) -> AgentWidgetSettings | None:
        """The agent's website widget settings, or None when it has no widget yet. Needs agents:read.

        ``public_id`` is what the embed snippet and ``widgets.create_ticket()`` take.
        """
        return await self._client._request(_spec(ops.AGENT_WIDGET_GET, agent_id, options), _parse_widget)


# --- Raw responses ------------------------------------------------------------------------------


class AgentClientToolsWithRawResponse:
    def __init__(self, tools: AgentClientTools) -> None:
        self.list = to_raw_response_wrapper(tools.list)
        self.create = to_raw_response_wrapper(tools.create)
        self.update = to_raw_response_wrapper(tools.update)
        self.remove = to_raw_response_wrapper(tools.remove)


class AsyncAgentClientToolsWithRawResponse:
    def __init__(self, tools: AsyncAgentClientTools) -> None:
        self.list = async_to_raw_response_wrapper(tools.list)
        self.create = async_to_raw_response_wrapper(tools.create)
        self.update = async_to_raw_response_wrapper(tools.update)
        self.remove = async_to_raw_response_wrapper(tools.remove)


class AgentGreetingPresetsWithRawResponse:
    def __init__(self, presets: AgentGreetingPresets) -> None:
        self.list = to_raw_response_wrapper(presets.list)
        self.put = to_raw_response_wrapper(presets.put)
        self.remove = to_raw_response_wrapper(presets.remove)


class AsyncAgentGreetingPresetsWithRawResponse:
    def __init__(self, presets: AsyncAgentGreetingPresets) -> None:
        self.list = async_to_raw_response_wrapper(presets.list)
        self.put = async_to_raw_response_wrapper(presets.put)
        self.remove = async_to_raw_response_wrapper(presets.remove)


class AgentVariablesWithRawResponse:
    def __init__(self, variables: AgentVariables) -> None:
        self.usage = to_raw_response_wrapper(variables.usage)
        self.rename = to_raw_response_wrapper(variables.rename)


class AsyncAgentVariablesWithRawResponse:
    def __init__(self, variables: AsyncAgentVariables) -> None:
        self.usage = async_to_raw_response_wrapper(variables.usage)
        self.rename = async_to_raw_response_wrapper(variables.rename)


class AgentWidgetWithRawResponse:
    def __init__(self, widget: AgentWidget) -> None:
        self.get = to_raw_response_wrapper(widget.get)


class AsyncAgentWidgetWithRawResponse:
    def __init__(self, widget: AsyncAgentWidget) -> None:
        self.get = async_to_raw_response_wrapper(widget.get)
