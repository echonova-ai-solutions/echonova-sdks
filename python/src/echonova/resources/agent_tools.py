"""The tools on an agent: the built-in ones, and the workspace tools attached to it."""

from __future__ import annotations

from collections.abc import Sequence

from typing_extensions import Unpack

from .. import _operations as ops
from .._base_client import RequestSpec
from .._response import async_to_raw_response_wrapper, to_raw_response_wrapper
from ..errors import UsageError
from ..types.agent_models import AgentToolList
from ..types.agent_params import ToolAssignmentInput
from ..types.params import RequestOptions
from ._base import AgentRef, AsyncResource, SyncResource, _id, agent_id_of, api_body, model_parser

__all__ = ["AgentTools", "AsyncAgentTools"]

_PARSE = model_parser(AgentToolList)


def _list_spec(agent_id: AgentRef, options: RequestOptions) -> RequestSpec:
    return RequestSpec(ops.AGENT_TOOLS_LIST, path_params={"agentId": agent_id_of(agent_id)}, options=options)


def _ids_spec(op: ops.Operation, agent_id: AgentRef, tool_ids: Sequence[str], options: RequestOptions) -> RequestSpec:
    if isinstance(tool_ids, str) or not isinstance(tool_ids, Sequence) or not all(isinstance(i, str) for i in tool_ids):
        raise UsageError("tool_ids must be a list of tool IDs")
    path_params = {"agentId": agent_id_of(agent_id)}
    return RequestSpec(op, path_params=path_params, json={"toolIds": list(tool_ids)}, options=options)


def _assignments_spec(
    agent_id: AgentRef, tool_id: str, assignments: Sequence[ToolAssignmentInput], options: RequestOptions
) -> RequestSpec:
    path_params = {"agentId": agent_id_of(agent_id), "toolId": _id(tool_id, "tool_id")}
    body = api_body({"assignments": assignments})
    return RequestSpec(ops.AGENT_TOOLS_SET_ASSIGNMENTS, path_params=path_params, json=body, options=options)


# --- Sync ---------------------------------------------------------------------------------------


class AgentTools(SyncResource):
    def list(self, agent_id: AgentRef, **options: Unpack[RequestOptions]) -> AgentToolList:
        """The built-in tools with whether each is on, and the workspace tools attached. Needs agents:read.

        Tool URLs and credentials are never returned here.
        """
        return self._client._request(_list_spec(agent_id, options), _PARSE)

    def attach(self, agent_id: AgentRef, tool_ids: Sequence[str], **options: Unpack[RequestOptions]) -> AgentToolList:
        """Attach workspace tools (IDs from ``tools.list()``) to the agent; tools already attached stay.

        If any ID is unknown, nothing is attached. Needs agents:write, and the key's creator also
        needs Manage tools.
        """
        return self._client._request(_ids_spec(ops.AGENT_TOOLS_ATTACH, agent_id, tool_ids, options), _PARSE)

    def detach(self, agent_id: AgentRef, tool_ids: Sequence[str], **options: Unpack[RequestOptions]) -> AgentToolList:
        """Detach tools from the agent; IDs that aren't attached are ignored, and the tools stay in the workspace.

        Needs agents:write, and the key's creator also needs Manage tools.
        """
        return self._client._request(_ids_spec(ops.AGENT_TOOLS_DETACH, agent_id, tool_ids, options), _PARSE)

    def set_assignments(
        self,
        agent_id: AgentRef,
        tool_id: str,
        assignments: Sequence[ToolAssignmentInput],
        **options: Unpack[RequestOptions],
    ) -> AgentToolList:
        """Replace what an attached tool's answer saves into the agent's state variables; ``[]`` removes them all.

        After the tool's successful call, each ``path`` (such as ``order.status``) of its answer is
        saved into the state variable ``variable``. Needs agents:write, and the key's creator also
        needs Manage tools. A lost response is not retried, because the change may have been made.
        """
        return self._client._request(_assignments_spec(agent_id, tool_id, assignments, options), _PARSE)


# --- Async --------------------------------------------------------------------------------------


class AsyncAgentTools(AsyncResource):
    async def list(self, agent_id: AgentRef, **options: Unpack[RequestOptions]) -> AgentToolList:
        """The built-in tools with whether each is on, and the workspace tools attached. Needs agents:read.

        Tool URLs and credentials are never returned here.
        """
        return await self._client._request(_list_spec(agent_id, options), _PARSE)

    async def attach(
        self, agent_id: AgentRef, tool_ids: Sequence[str], **options: Unpack[RequestOptions]
    ) -> AgentToolList:
        """Attach workspace tools (IDs from ``tools.list()``) to the agent; tools already attached stay.

        If any ID is unknown, nothing is attached. Needs agents:write, and the key's creator also
        needs Manage tools.
        """
        return await self._client._request(_ids_spec(ops.AGENT_TOOLS_ATTACH, agent_id, tool_ids, options), _PARSE)

    async def detach(
        self, agent_id: AgentRef, tool_ids: Sequence[str], **options: Unpack[RequestOptions]
    ) -> AgentToolList:
        """Detach tools from the agent; IDs that aren't attached are ignored, and the tools stay in the workspace.

        Needs agents:write, and the key's creator also needs Manage tools.
        """
        return await self._client._request(_ids_spec(ops.AGENT_TOOLS_DETACH, agent_id, tool_ids, options), _PARSE)

    async def set_assignments(
        self,
        agent_id: AgentRef,
        tool_id: str,
        assignments: Sequence[ToolAssignmentInput],
        **options: Unpack[RequestOptions],
    ) -> AgentToolList:
        """Replace what an attached tool's answer saves into the agent's state variables; ``[]`` removes them all.

        After the tool's successful call, each ``path`` (such as ``order.status``) of its answer is
        saved into the state variable ``variable``. Needs agents:write, and the key's creator also
        needs Manage tools. A lost response is not retried, because the change may have been made.
        """
        return await self._client._request(_assignments_spec(agent_id, tool_id, assignments, options), _PARSE)


# --- Raw responses ------------------------------------------------------------------------------


class AgentToolsWithRawResponse:
    def __init__(self, tools: AgentTools) -> None:
        self.list = to_raw_response_wrapper(tools.list)
        self.attach = to_raw_response_wrapper(tools.attach)
        self.detach = to_raw_response_wrapper(tools.detach)
        self.set_assignments = to_raw_response_wrapper(tools.set_assignments)


class AsyncAgentToolsWithRawResponse:
    def __init__(self, tools: AsyncAgentTools) -> None:
        self.list = async_to_raw_response_wrapper(tools.list)
        self.attach = async_to_raw_response_wrapper(tools.attach)
        self.detach = async_to_raw_response_wrapper(tools.detach)
        self.set_assignments = async_to_raw_response_wrapper(tools.set_assignments)
