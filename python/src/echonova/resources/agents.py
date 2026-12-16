"""Agent sessions: start a live voice or chat session with an agent from your server, list, check and end them."""

from __future__ import annotations

from collections.abc import Mapping, Sequence
from typing import TYPE_CHECKING, Literal

from typing_extensions import Unpack

from .. import _operations as ops
from .._base_client import RequestSpec
from .._core._envelope import MalformedEnvelopeError
from .._polling import check_wait_timeout
from .._response import ApiResponse, async_to_raw_response_wrapper, to_raw_response_wrapper
from ..errors import UsageError
from ..types.models import ActiveAgentSession, AgentSessionDetail, StartedAgentSession
from ..types.params import ClientTool, FirstMessage, RequestOptions, VariableValue
from ._base import AsyncResource, SyncResource, compact, model_parser

if TYPE_CHECKING:
    from .._client import AsyncEchoNova, EchoNova

__all__ = ["AgentSessions", "Agents", "AsyncAgentSessions", "AsyncAgents"]

Channel = Literal["voice", "chat"] | str
ActiveSessions = list[ActiveAgentSession]  # the resource's own list() hides the built-in in its annotations
CallType = Literal["voice", "avatar"] | str


def _id(value: object, name: str) -> str:
    if not isinstance(value, str) or not value.strip():
        raise UsageError(f"{name} must be a non-empty string")
    return value.strip()


def _parse_active(response: ApiResponse) -> ActiveSessions:
    if not isinstance(response.data, list):
        raise MalformedEnvelopeError("expected a list of sessions")
    return [ActiveAgentSession._from_json(item, request_id=response.request_id) for item in response.data]


def _start_spec(
    agent_id: str,
    body: dict[str, object],
    idempotency_key: str | None,
    wait_timeout: float | None,
    options: RequestOptions,
) -> RequestSpec:
    return RequestSpec(
        ops.AGENT_SESSIONS_START,
        path_params={"agentId": _id(agent_id, "agent_id")},
        json=body,
        options=options,
        idempotency_key=idempotency_key,
        in_progress_wait=check_wait_timeout(wait_timeout),
    )


def _list_spec(agent_id: str, status: str, options: RequestOptions) -> RequestSpec:
    path_params = {"agentId": _id(agent_id, "agent_id")}
    return RequestSpec(ops.AGENT_SESSIONS_LIST, path_params=path_params, query={"status": status}, options=options)


def _session_spec(op: ops.Operation, agent_id: str, session_id: str, options: RequestOptions) -> RequestSpec:
    path_params = {"agentId": _id(agent_id, "agent_id"), "sessionId": _id(session_id, "session_id")}
    return RequestSpec(op, path_params=path_params, options=options)


# --- Sync ---------------------------------------------------------------------------------------


class AgentSessions(SyncResource):
    def start(
        self,
        agent_id: str,
        *,
        channel: Channel | None = None,
        language: str | None = None,
        variables: Mapping[str, VariableValue] | None = None,
        first_message: FirstMessage | None = None,
        idle_timeout_seconds: int | None = None,
        max_pause_seconds: int | None = None,
        client_tools: Sequence[ClientTool] | None = None,
        call_type: CallType | None = None,
        draft_workflow: bool | None = None,
        idempotency_key: str | None = None,
        wait_timeout: float | None = None,
        **options: Unpack[RequestOptions],
    ) -> StartedAgentSession:
        """Start a live session with an agent. Call it from your server, with a key that has the agents:talk scope.

        The result carries a one-time room ``token`` and the room's ``ws_url``: hand the
        token only to the client that joins the room, and never log or store it. End the
        session with ``end()``. Everything you leave out keeps the agent's own setting.

        - ``channel``: ``voice`` (the API's default) or ``chat``.
        - ``language``: such as ``ar``; one of the agent's voices must speak it.
        - ``variables``: values for the agent's ``{{ variables }}``, up to 50 and 2 KB. A
          name that starts with ``secret__`` reaches tool headers only, never the model.
        - ``first_message``: how the agent opens; see ``FirstMessage``.
        - ``idle_timeout_seconds`` (30 to 600): silence before the agent ends the call.
          ``max_pause_seconds`` (0 to 600): the longest pause; 0 turns pausing off. Voice only.
        - ``client_tools``: tools the joining app runs, on top of the agent's saved ones.
        - ``call_type``: ``avatar`` for a video call, when the agent and the plan have it.
        - ``draft_workflow``: run the agent's unpublished workflow, to test it.

        Every call sends an Idempotency-Key, so it is retried safely after a lost response
        or a server error: the API answers a repeat with the same session and token. Pass
        your own ``idempotency_key`` to repeat a start yourself, within 10 minutes; after
        that it starts a new session. ``wait_timeout`` is how long to wait for an earlier
        start with the same key that is still running.

        A busy agent raises ``ConcurrencyLimitError`` and isn't retried: try again after
        its ``retry_after``.
        """
        body = compact(
            channel=channel,
            language=language,
            variables=dict(variables) if variables is not None else None,
            first_message=first_message,
            idle_timeout_seconds=idle_timeout_seconds,
            max_pause_seconds=max_pause_seconds,
            client_tools=list(client_tools) if client_tools is not None else None,
            call_type=call_type,
            draft_workflow=draft_workflow,
        )
        spec = _start_spec(agent_id, body, idempotency_key, wait_timeout, options)
        return self._client._request(spec, model_parser(StartedAgentSession))

    def list(
        self, agent_id: str, *, status: Literal["active"] = "active", **options: Unpack[RequestOptions]
    ) -> ActiveSessions:
        """The agent's open sessions, newest first: end the ones you no longer use.

        Only sessions started through the API or the portal; phone calls and website widgets aren't listed.
        """
        return self._client._request(_list_spec(agent_id, status, options), _parse_active)

    def get(self, agent_id: str, session_id: str, **options: Unpack[RequestOptions]) -> AgentSessionDetail:
        """The session's status, what it started with and why it ended. The token is never returned again."""
        spec = _session_spec(ops.AGENT_SESSIONS_GET, agent_id, session_id, options)
        return self._client._request(spec, model_parser(AgentSessionDetail))

    def end(self, agent_id: str, session_id: str, **options: Unpack[RequestOptions]) -> AgentSessionDetail:
        """End the session and close its room. Ending one that already ended returns its final status."""
        spec = _session_spec(ops.AGENT_SESSIONS_END, agent_id, session_id, options)
        return self._client._request(spec, model_parser(AgentSessionDetail))


class Agents(SyncResource):
    def __init__(self, client: EchoNova) -> None:
        super().__init__(client)
        self.sessions = AgentSessions(client)


# --- Async --------------------------------------------------------------------------------------


class AsyncAgentSessions(AsyncResource):
    async def start(
        self,
        agent_id: str,
        *,
        channel: Channel | None = None,
        language: str | None = None,
        variables: Mapping[str, VariableValue] | None = None,
        first_message: FirstMessage | None = None,
        idle_timeout_seconds: int | None = None,
        max_pause_seconds: int | None = None,
        client_tools: Sequence[ClientTool] | None = None,
        call_type: CallType | None = None,
        draft_workflow: bool | None = None,
        idempotency_key: str | None = None,
        wait_timeout: float | None = None,
        **options: Unpack[RequestOptions],
    ) -> StartedAgentSession:
        """Start a live session with an agent. Call it from your server, with a key that has the agents:talk scope.

        The result carries a one-time room ``token`` and the room's ``ws_url``: hand the
        token only to the client that joins the room, and never log or store it. End the
        session with ``end()``. Everything you leave out keeps the agent's own setting.

        - ``channel``: ``voice`` (the API's default) or ``chat``.
        - ``language``: such as ``ar``; one of the agent's voices must speak it.
        - ``variables``: values for the agent's ``{{ variables }}``, up to 50 and 2 KB. A
          name that starts with ``secret__`` reaches tool headers only, never the model.
        - ``first_message``: how the agent opens; see ``FirstMessage``.
        - ``idle_timeout_seconds`` (30 to 600): silence before the agent ends the call.
          ``max_pause_seconds`` (0 to 600): the longest pause; 0 turns pausing off. Voice only.
        - ``client_tools``: tools the joining app runs, on top of the agent's saved ones.
        - ``call_type``: ``avatar`` for a video call, when the agent and the plan have it.
        - ``draft_workflow``: run the agent's unpublished workflow, to test it.

        Every call sends an Idempotency-Key, so it is retried safely after a lost response
        or a server error: the API answers a repeat with the same session and token. Pass
        your own ``idempotency_key`` to repeat a start yourself, within 10 minutes; after
        that it starts a new session. ``wait_timeout`` is how long to wait for an earlier
        start with the same key that is still running.

        A busy agent raises ``ConcurrencyLimitError`` and isn't retried: try again after
        its ``retry_after``.
        """
        body = compact(
            channel=channel,
            language=language,
            variables=dict(variables) if variables is not None else None,
            first_message=first_message,
            idle_timeout_seconds=idle_timeout_seconds,
            max_pause_seconds=max_pause_seconds,
            client_tools=list(client_tools) if client_tools is not None else None,
            call_type=call_type,
            draft_workflow=draft_workflow,
        )
        spec = _start_spec(agent_id, body, idempotency_key, wait_timeout, options)
        return await self._client._request(spec, model_parser(StartedAgentSession))

    async def list(
        self, agent_id: str, *, status: Literal["active"] = "active", **options: Unpack[RequestOptions]
    ) -> ActiveSessions:
        """The agent's open sessions, newest first: end the ones you no longer use.

        Only sessions started through the API or the portal; phone calls and website widgets aren't listed.
        """
        return await self._client._request(_list_spec(agent_id, status, options), _parse_active)

    async def get(self, agent_id: str, session_id: str, **options: Unpack[RequestOptions]) -> AgentSessionDetail:
        """The session's status, what it started with and why it ended. The token is never returned again."""
        spec = _session_spec(ops.AGENT_SESSIONS_GET, agent_id, session_id, options)
        return await self._client._request(spec, model_parser(AgentSessionDetail))

    async def end(self, agent_id: str, session_id: str, **options: Unpack[RequestOptions]) -> AgentSessionDetail:
        """End the session and close its room. Ending one that already ended returns its final status."""
        spec = _session_spec(ops.AGENT_SESSIONS_END, agent_id, session_id, options)
        return await self._client._request(spec, model_parser(AgentSessionDetail))


class AsyncAgents(AsyncResource):
    def __init__(self, client: AsyncEchoNova) -> None:
        super().__init__(client)
        self.sessions = AsyncAgentSessions(client)


# --- Raw responses ------------------------------------------------------------------------------


class AgentSessionsWithRawResponse:
    def __init__(self, sessions: AgentSessions) -> None:
        self.start = to_raw_response_wrapper(sessions.start)
        self.list = to_raw_response_wrapper(sessions.list)
        self.get = to_raw_response_wrapper(sessions.get)
        self.end = to_raw_response_wrapper(sessions.end)


class AgentsWithRawResponse:
    def __init__(self, agents: Agents) -> None:
        self.sessions = AgentSessionsWithRawResponse(agents.sessions)


class AsyncAgentSessionsWithRawResponse:
    def __init__(self, sessions: AsyncAgentSessions) -> None:
        self.start = async_to_raw_response_wrapper(sessions.start)
        self.list = async_to_raw_response_wrapper(sessions.list)
        self.get = async_to_raw_response_wrapper(sessions.get)
        self.end = async_to_raw_response_wrapper(sessions.end)


class AsyncAgentsWithRawResponse:
    def __init__(self, agents: AsyncAgents) -> None:
        self.sessions = AsyncAgentSessionsWithRawResponse(agents.sessions)
