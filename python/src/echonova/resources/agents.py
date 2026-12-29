"""Agents: create, list, change, compare, copy, archive and restore them, and run live sessions with them."""

from __future__ import annotations

from collections.abc import Mapping, Sequence
from typing import TYPE_CHECKING, Any, Literal

from typing_extensions import Unpack

from .. import _operations as ops
from .._base_client import RequestSpec
from .._pagination import AsyncPage, AsyncPageRequest, Page
from .._polling import check_wait_timeout
from .._response import ApiResponse, async_to_raw_response_wrapper, to_raw_response_wrapper
from ..errors import UsageError
from ..types.agent_models import Agent, AgentComparison, AgentSummary
from ..types.agent_params import (
    AgentAvatarInput,
    AgentDbToolsInput,
    AgentFillersInput,
    AgentInterruptionInput,
    AgentOpeningInput,
    AgentRagInput,
    AgentSettingsInput,
    AgentVariableInput,
    AgentVoiceInput,
)
from ..types.models import ActiveAgentSession, AgentSessionDetail, StartedAgentSession
from ..types.params import ClientTool, FirstMessage, RequestOptions, VariableValue
from ._base import (
    AgentRef,
    AsyncResource,
    SyncResource,
    _id,
    agent_id_of,
    api_body,
    compact,
    list_parser,
    model_parser,
    page_data,
)
from .agent_conversations import (
    AgentConversations,
    AgentConversationsWithRawResponse,
    AgentTestRuns,
    AgentTestRunsWithRawResponse,
    AsyncAgentConversations,
    AsyncAgentConversationsWithRawResponse,
    AsyncAgentTestRuns,
    AsyncAgentTestRunsWithRawResponse,
)
from .agent_knowledge import (
    AgentKnowledge,
    AgentKnowledgeWithRawResponse,
    AsyncAgentKnowledge,
    AsyncAgentKnowledgeWithRawResponse,
)
from .agent_settings import (
    AgentClientTools,
    AgentClientToolsWithRawResponse,
    AgentGreetingPresets,
    AgentGreetingPresetsWithRawResponse,
    AgentVariables,
    AgentVariablesWithRawResponse,
    AgentWidget,
    AgentWidgetWithRawResponse,
    AsyncAgentClientTools,
    AsyncAgentClientToolsWithRawResponse,
    AsyncAgentGreetingPresets,
    AsyncAgentGreetingPresetsWithRawResponse,
    AsyncAgentVariables,
    AsyncAgentVariablesWithRawResponse,
    AsyncAgentWidget,
    AsyncAgentWidgetWithRawResponse,
)
from .agent_tools import AgentTools, AgentToolsWithRawResponse, AsyncAgentTools, AsyncAgentToolsWithRawResponse
from .agent_workflow import (
    AgentWorkflow,
    AgentWorkflowWithRawResponse,
    AsyncAgentWorkflow,
    AsyncAgentWorkflowWithRawResponse,
)

if TYPE_CHECKING:
    from .._client import AsyncEchoNova, EchoNova

__all__ = ["AgentSessions", "Agents", "AsyncAgentSessions", "AsyncAgents"]

Channel = Literal["voice", "chat"] | str
ActiveSessions = list[ActiveAgentSession]  # the resource's own list() hides the built-in in its annotations
CallType = Literal["voice", "avatar"] | str
AgentStatus = Literal["active", "archived"] | str
GreetingMode = Literal["text", "generated", "none"] | str


def _start_spec(
    agent_id: AgentRef,
    body: dict[str, object],
    idempotency_key: str | None,
    wait_timeout: float | None,
    options: RequestOptions,
) -> RequestSpec:
    return RequestSpec(
        ops.AGENT_SESSIONS_START,
        path_params={"agentId": agent_id_of(agent_id)},
        json=body,
        options=options,
        idempotency_key=idempotency_key,
        in_progress_wait=check_wait_timeout(wait_timeout),
    )


def _list_spec(agent_id: AgentRef, status: str, options: RequestOptions) -> RequestSpec:
    path_params = {"agentId": agent_id_of(agent_id)}
    return RequestSpec(ops.AGENT_SESSIONS_LIST, path_params=path_params, query={"status": status}, options=options)


def _session_spec(op: ops.Operation, agent_id: AgentRef, session_id: str, options: RequestOptions) -> RequestSpec:
    path_params = {"agentId": agent_id_of(agent_id), "sessionId": _id(session_id, "session_id")}
    return RequestSpec(op, path_params=path_params, options=options)


def _agent_spec(op: ops.Operation, agent_id: AgentRef, options: RequestOptions, **kwargs: Any) -> RequestSpec:
    return RequestSpec(op, path_params={"agentId": agent_id_of(agent_id)}, options=options, **kwargs)


def _create_spec(
    idempotency_key: str | None, wait_timeout: float | None, options: RequestOptions, **fields: Any
) -> RequestSpec:
    return RequestSpec(
        ops.AGENTS_CREATE,
        json=api_body(fields),
        options=options,
        idempotency_key=idempotency_key,
        in_progress_wait=check_wait_timeout(wait_timeout),
    )


def _update_spec(agent_id: AgentRef, options: RequestOptions, **fields: Any) -> RequestSpec:
    return _agent_spec(ops.AGENTS_UPDATE, agent_id, options, json=api_body(fields))  # only the fields set are sent


def _duplicate_spec(
    agent_id: AgentRef,
    name: str | None,
    idempotency_key: str | None,
    wait_timeout: float | None,
    options: RequestOptions,
) -> RequestSpec:
    return _agent_spec(
        ops.AGENTS_DUPLICATE,
        agent_id,
        options,
        json=api_body({"name": name}),  # the body is required: {} names the copy after the original
        idempotency_key=idempotency_key,
        in_progress_wait=check_wait_timeout(wait_timeout),
    )


def _list_agents_query(offset: int | None, limit: int | None, status: str | None, q: str | None) -> dict[str, Any]:
    return compact(offset=offset, limit=limit, status=status, q=q)


def _compare_spec(ids: Sequence[AgentRef], options: RequestOptions) -> RequestSpec:
    if isinstance(ids, str) or not isinstance(ids, Sequence):
        raise UsageError("ids must be a list of agent IDs or agents")
    query = {"ids": ",".join(agent_id_of(agent) for agent in ids)}  # the API takes one comma-separated value
    return RequestSpec(ops.AGENTS_COMPARE, query=query, options=options)


# --- Sync ---------------------------------------------------------------------------------------


class AgentSessions(SyncResource):
    def start(
        self,
        agent_id: AgentRef,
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
        self, agent_id: AgentRef, *, status: Literal["active"] = "active", **options: Unpack[RequestOptions]
    ) -> ActiveSessions:
        """The agent's open sessions, newest first: end the ones you no longer use.

        Only sessions started through the API or the portal; phone calls and website widgets aren't listed.
        """
        return self._client._request(_list_spec(agent_id, status, options), list_parser(ActiveAgentSession))

    def get(self, agent_id: AgentRef, session_id: str, **options: Unpack[RequestOptions]) -> AgentSessionDetail:
        """The session's status, what it started with and why it ended. The token is never returned again."""
        spec = _session_spec(ops.AGENT_SESSIONS_GET, agent_id, session_id, options)
        return self._client._request(spec, model_parser(AgentSessionDetail))

    def end(self, agent_id: AgentRef, session_id: str, **options: Unpack[RequestOptions]) -> AgentSessionDetail:
        """End the session and close its room. Ending one that already ended returns its final status."""
        spec = _session_spec(ops.AGENT_SESSIONS_END, agent_id, session_id, options)
        return self._client._request(spec, model_parser(AgentSessionDetail))


class Agents(SyncResource):
    def __init__(self, client: EchoNova) -> None:
        super().__init__(client)
        self.sessions = AgentSessions(client)
        self.conversations = AgentConversations(client)
        self.test_runs = AgentTestRuns(client)
        self.knowledge = AgentKnowledge(client)
        self.tools = AgentTools(client)
        self.workflow = AgentWorkflow(client)
        self.client_tools = AgentClientTools(client)
        self.greeting_presets = AgentGreetingPresets(client)
        self.variables = AgentVariables(client)
        self.widget = AgentWidget(client)

    def list(
        self,
        *,
        offset: int | None = None,
        limit: int | None = None,
        status: AgentStatus | None = None,
        q: str | None = None,
        **options: Unpack[RequestOptions],
    ) -> Page[AgentSummary]:
        """List agents, last changed first; iterating the page continues through the next pages. Needs agents:read.

        Without ``status`` it lists every agent that isn't archived. ``q`` matches part of the name.
        """

        def parse(response: ApiResponse) -> Page[AgentSummary]:
            items, total, raw = page_data(response, AgentSummary)
            return Page(
                items=items,
                total=total,
                offset=offset or 0,
                limit=limit,
                request_id=response.request_id,
                raw=raw,
                fetch=lambda next_offset: self.list(offset=next_offset, limit=limit, status=status, q=q, **options),
            )

        query = _list_agents_query(offset, limit, status, q)
        return self._client._request(RequestSpec(ops.AGENTS_LIST, query=query, options=options), parse)

    def get(self, agent_id: AgentRef, **options: Unpack[RequestOptions]) -> Agent:
        """Get an agent with all its settings. Needs agents:read."""
        return self._client._request(_agent_spec(ops.AGENTS_GET, agent_id, options), model_parser(Agent))

    def create(
        self,
        *,
        name: str,
        system_prompt: str,
        voices: Sequence[AgentVoiceInput],
        llm_model: str,
        description: str | None = None,
        first_message: str | None = None,
        variables: Sequence[AgentVariableInput] | None = None,
        idempotency_key: str | None = None,
        wait_timeout: float | None = None,
        **options: Unpack[RequestOptions],
    ) -> Agent:
        """Create an agent. Needs agents:write.

        ``voices`` come from ``agent_voices.list()`` and ``llm_model`` from ``llm.models()``.
        Every call sends an Idempotency-Key, so a lost response is retried without making a
        second agent; pass your own ``idempotency_key`` to repeat a create yourself. While an
        earlier request with the same key still runs, it sends the call again every 5 s, for up
        to ``wait_timeout`` seconds (1,200 by default, and never past ``deadline``).
        """
        spec = _create_spec(
            idempotency_key,
            wait_timeout,
            options,
            name=name,
            system_prompt=system_prompt,
            voices=voices,
            llm_model=llm_model,
            description=description,
            first_message=first_message,
            variables=variables,
        )
        return self._client._request(spec, model_parser(Agent))

    def update(
        self,
        agent_id: AgentRef,
        *,
        name: str | None = None,
        description: str | None = None,
        system_prompt: str | None = None,
        first_message: str | None = None,
        greeting_mode: GreetingMode | None = None,
        variables: Sequence[AgentVariableInput] | None = None,
        voices: Sequence[AgentVoiceInput] | None = None,
        llm_model: str | None = None,
        llm_temperature: float | None = None,
        llm_reasoning_effort: str | None = None,
        settings: AgentSettingsInput | None = None,
        rag: AgentRagInput | None = None,
        db_tools: AgentDbToolsInput | None = None,
        sound_tags: bool | None = None,
        fillers: AgentFillersInput | None = None,
        interruption: AgentInterruptionInput | None = None,
        opening: AgentOpeningInput | None = None,
        variables_on_missing: str | None = None,
        calls_offered: str | None = None,
        avatar: AgentAvatarInput | None = None,
        **options: Unpack[RequestOptions],
    ) -> Agent:
        """Change an agent: only the fields you pass are sent, the rest keep their value. Needs agents:write.

        An empty ``description`` or ``first_message`` clears it; a ``None`` inside ``settings`` limits
        removes that cap. ``variables`` and ``voices`` replace the whole list. Linking databases
        (``db_tools``) also needs Manage tools for the key's creator. A lost response is not
        retried, because the change may have been made.
        """
        spec = _update_spec(
            agent_id,
            options,
            name=name,
            description=description,
            system_prompt=system_prompt,
            first_message=first_message,
            greeting_mode=greeting_mode,
            variables=variables,
            voices=voices,
            llm_model=llm_model,
            llm_temperature=llm_temperature,
            llm_reasoning_effort=llm_reasoning_effort,
            settings=settings,
            rag=rag,
            db_tools=db_tools,
            sound_tags=sound_tags,
            fillers=fillers,
            interruption=interruption,
            opening=opening,
            variables_on_missing=variables_on_missing,
            calls_offered=calls_offered,
            avatar=avatar,
        )
        return self._client._request(spec, model_parser(Agent))

    def compare(self, ids: Sequence[AgentRef], **options: Unpack[RequestOptions]) -> AgentComparison:
        """Compare 2 to 4 agents side by side, with their numbers for the last 30 days. Needs agents:read."""
        return self._client._request(_compare_spec(ids, options), model_parser(AgentComparison))

    def duplicate(
        self,
        agent_id: AgentRef,
        *,
        name: str | None = None,
        idempotency_key: str | None = None,
        wait_timeout: float | None = None,
        **options: Unpack[RequestOptions],
    ) -> Agent:
        """Copy an agent; without ``name`` the copy is the original's name with (copy) added. Needs agents:write.

        Every call sends an Idempotency-Key, so a lost response is retried without making a second
        copy. ``idempotency_key`` and ``wait_timeout`` work as in ``create()``.
        """
        spec = _duplicate_spec(agent_id, name, idempotency_key, wait_timeout, options)
        return self._client._request(spec, model_parser(Agent))

    def archive(self, agent_id: AgentRef, **options: Unpack[RequestOptions]) -> Agent:
        """Archive an agent: it answers on no channel until restored, and nothing is deleted. Needs agents:write."""
        return self._client._request(_agent_spec(ops.AGENTS_ARCHIVE, agent_id, options), model_parser(Agent))

    def restore(self, agent_id: AgentRef, **options: Unpack[RequestOptions]) -> Agent:
        """Restore an archived agent. Needs agents:write."""
        return self._client._request(_agent_spec(ops.AGENTS_RESTORE, agent_id, options), model_parser(Agent))


# --- Async --------------------------------------------------------------------------------------


class AsyncAgentSessions(AsyncResource):
    async def start(
        self,
        agent_id: AgentRef,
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
        self, agent_id: AgentRef, *, status: Literal["active"] = "active", **options: Unpack[RequestOptions]
    ) -> ActiveSessions:
        """The agent's open sessions, newest first: end the ones you no longer use.

        Only sessions started through the API or the portal; phone calls and website widgets aren't listed.
        """
        return await self._client._request(_list_spec(agent_id, status, options), list_parser(ActiveAgentSession))

    async def get(self, agent_id: AgentRef, session_id: str, **options: Unpack[RequestOptions]) -> AgentSessionDetail:
        """The session's status, what it started with and why it ended. The token is never returned again."""
        spec = _session_spec(ops.AGENT_SESSIONS_GET, agent_id, session_id, options)
        return await self._client._request(spec, model_parser(AgentSessionDetail))

    async def end(self, agent_id: AgentRef, session_id: str, **options: Unpack[RequestOptions]) -> AgentSessionDetail:
        """End the session and close its room. Ending one that already ended returns its final status."""
        spec = _session_spec(ops.AGENT_SESSIONS_END, agent_id, session_id, options)
        return await self._client._request(spec, model_parser(AgentSessionDetail))


class AsyncAgents(AsyncResource):
    def __init__(self, client: AsyncEchoNova) -> None:
        super().__init__(client)
        self.sessions = AsyncAgentSessions(client)
        self.conversations = AsyncAgentConversations(client)
        self.test_runs = AsyncAgentTestRuns(client)
        self.knowledge = AsyncAgentKnowledge(client)
        self.tools = AsyncAgentTools(client)
        self.workflow = AsyncAgentWorkflow(client)
        self.client_tools = AsyncAgentClientTools(client)
        self.greeting_presets = AsyncAgentGreetingPresets(client)
        self.variables = AsyncAgentVariables(client)
        self.widget = AsyncAgentWidget(client)

    def list(
        self,
        *,
        offset: int | None = None,
        limit: int | None = None,
        status: AgentStatus | None = None,
        q: str | None = None,
        **options: Unpack[RequestOptions],
    ) -> AsyncPageRequest[AgentSummary]:
        """List agents, last changed first: ``await`` for one page, or ``async for`` over all. Needs agents:read.

        Without ``status`` it lists every agent that isn't archived. ``q`` matches part of the name.
        """

        def parse(response: ApiResponse) -> AsyncPage[AgentSummary]:
            items, total, raw = page_data(response, AgentSummary)
            return AsyncPage(
                items=items,
                total=total,
                offset=offset or 0,
                limit=limit,
                request_id=response.request_id,
                raw=raw,
                fetch=lambda next_offset: self.list(offset=next_offset, limit=limit, status=status, q=q, **options),
            )

        spec = RequestSpec(ops.AGENTS_LIST, query=_list_agents_query(offset, limit, status, q), options=options)
        return AsyncPageRequest(lambda: self._client._request(spec, parse))

    async def get(self, agent_id: AgentRef, **options: Unpack[RequestOptions]) -> Agent:
        """Get an agent with all its settings. Needs agents:read."""
        return await self._client._request(_agent_spec(ops.AGENTS_GET, agent_id, options), model_parser(Agent))

    async def create(
        self,
        *,
        name: str,
        system_prompt: str,
        voices: Sequence[AgentVoiceInput],
        llm_model: str,
        description: str | None = None,
        first_message: str | None = None,
        variables: Sequence[AgentVariableInput] | None = None,
        idempotency_key: str | None = None,
        wait_timeout: float | None = None,
        **options: Unpack[RequestOptions],
    ) -> Agent:
        """Create an agent. Needs agents:write.

        ``voices`` come from ``agent_voices.list()`` and ``llm_model`` from ``llm.models()``.
        Every call sends an Idempotency-Key, so a lost response is retried without making a
        second agent; pass your own ``idempotency_key`` to repeat a create yourself. While an
        earlier request with the same key still runs, it sends the call again every 5 s, for up
        to ``wait_timeout`` seconds (1,200 by default, and never past ``deadline``).
        """
        spec = _create_spec(
            idempotency_key,
            wait_timeout,
            options,
            name=name,
            system_prompt=system_prompt,
            voices=voices,
            llm_model=llm_model,
            description=description,
            first_message=first_message,
            variables=variables,
        )
        return await self._client._request(spec, model_parser(Agent))

    async def update(
        self,
        agent_id: AgentRef,
        *,
        name: str | None = None,
        description: str | None = None,
        system_prompt: str | None = None,
        first_message: str | None = None,
        greeting_mode: GreetingMode | None = None,
        variables: Sequence[AgentVariableInput] | None = None,
        voices: Sequence[AgentVoiceInput] | None = None,
        llm_model: str | None = None,
        llm_temperature: float | None = None,
        llm_reasoning_effort: str | None = None,
        settings: AgentSettingsInput | None = None,
        rag: AgentRagInput | None = None,
        db_tools: AgentDbToolsInput | None = None,
        sound_tags: bool | None = None,
        fillers: AgentFillersInput | None = None,
        interruption: AgentInterruptionInput | None = None,
        opening: AgentOpeningInput | None = None,
        variables_on_missing: str | None = None,
        calls_offered: str | None = None,
        avatar: AgentAvatarInput | None = None,
        **options: Unpack[RequestOptions],
    ) -> Agent:
        """Change an agent: only the fields you pass are sent, the rest keep their value. Needs agents:write.

        An empty ``description`` or ``first_message`` clears it; a ``None`` inside ``settings`` limits
        removes that cap. ``variables`` and ``voices`` replace the whole list. Linking databases
        (``db_tools``) also needs Manage tools for the key's creator. A lost response is not
        retried, because the change may have been made.
        """
        spec = _update_spec(
            agent_id,
            options,
            name=name,
            description=description,
            system_prompt=system_prompt,
            first_message=first_message,
            greeting_mode=greeting_mode,
            variables=variables,
            voices=voices,
            llm_model=llm_model,
            llm_temperature=llm_temperature,
            llm_reasoning_effort=llm_reasoning_effort,
            settings=settings,
            rag=rag,
            db_tools=db_tools,
            sound_tags=sound_tags,
            fillers=fillers,
            interruption=interruption,
            opening=opening,
            variables_on_missing=variables_on_missing,
            calls_offered=calls_offered,
            avatar=avatar,
        )
        return await self._client._request(spec, model_parser(Agent))

    async def compare(self, ids: Sequence[AgentRef], **options: Unpack[RequestOptions]) -> AgentComparison:
        """Compare 2 to 4 agents side by side, with their numbers for the last 30 days. Needs agents:read."""
        return await self._client._request(_compare_spec(ids, options), model_parser(AgentComparison))

    async def duplicate(
        self,
        agent_id: AgentRef,
        *,
        name: str | None = None,
        idempotency_key: str | None = None,
        wait_timeout: float | None = None,
        **options: Unpack[RequestOptions],
    ) -> Agent:
        """Copy an agent; without ``name`` the copy is the original's name with (copy) added. Needs agents:write.

        Every call sends an Idempotency-Key, so a lost response is retried without making a second
        copy. ``idempotency_key`` and ``wait_timeout`` work as in ``create()``.
        """
        spec = _duplicate_spec(agent_id, name, idempotency_key, wait_timeout, options)
        return await self._client._request(spec, model_parser(Agent))

    async def archive(self, agent_id: AgentRef, **options: Unpack[RequestOptions]) -> Agent:
        """Archive an agent: it answers on no channel until restored, and nothing is deleted. Needs agents:write."""
        return await self._client._request(_agent_spec(ops.AGENTS_ARCHIVE, agent_id, options), model_parser(Agent))

    async def restore(self, agent_id: AgentRef, **options: Unpack[RequestOptions]) -> Agent:
        """Restore an archived agent. Needs agents:write."""
        return await self._client._request(_agent_spec(ops.AGENTS_RESTORE, agent_id, options), model_parser(Agent))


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
        self.conversations = AgentConversationsWithRawResponse(agents.conversations)
        self.test_runs = AgentTestRunsWithRawResponse(agents.test_runs)
        self.knowledge = AgentKnowledgeWithRawResponse(agents.knowledge)
        self.tools = AgentToolsWithRawResponse(agents.tools)
        self.workflow = AgentWorkflowWithRawResponse(agents.workflow)
        self.client_tools = AgentClientToolsWithRawResponse(agents.client_tools)
        self.greeting_presets = AgentGreetingPresetsWithRawResponse(agents.greeting_presets)
        self.variables = AgentVariablesWithRawResponse(agents.variables)
        self.widget = AgentWidgetWithRawResponse(agents.widget)
        self.list = to_raw_response_wrapper(agents.list)
        self.get = to_raw_response_wrapper(agents.get)
        self.create = to_raw_response_wrapper(agents.create)
        self.update = to_raw_response_wrapper(agents.update)
        self.compare = to_raw_response_wrapper(agents.compare)
        self.duplicate = to_raw_response_wrapper(agents.duplicate)
        self.archive = to_raw_response_wrapper(agents.archive)
        self.restore = to_raw_response_wrapper(agents.restore)


class AsyncAgentSessionsWithRawResponse:
    def __init__(self, sessions: AsyncAgentSessions) -> None:
        self.start = async_to_raw_response_wrapper(sessions.start)
        self.list = async_to_raw_response_wrapper(sessions.list)
        self.get = async_to_raw_response_wrapper(sessions.get)
        self.end = async_to_raw_response_wrapper(sessions.end)


class AsyncAgentsWithRawResponse:
    def __init__(self, agents: AsyncAgents) -> None:
        self.sessions = AsyncAgentSessionsWithRawResponse(agents.sessions)
        self.conversations = AsyncAgentConversationsWithRawResponse(agents.conversations)
        self.test_runs = AsyncAgentTestRunsWithRawResponse(agents.test_runs)
        self.knowledge = AsyncAgentKnowledgeWithRawResponse(agents.knowledge)
        self.tools = AsyncAgentToolsWithRawResponse(agents.tools)
        self.workflow = AsyncAgentWorkflowWithRawResponse(agents.workflow)
        self.client_tools = AsyncAgentClientToolsWithRawResponse(agents.client_tools)
        self.greeting_presets = AsyncAgentGreetingPresetsWithRawResponse(agents.greeting_presets)
        self.variables = AsyncAgentVariablesWithRawResponse(agents.variables)
        self.widget = AsyncAgentWidgetWithRawResponse(agents.widget)
        self.list = async_to_raw_response_wrapper(agents.list)
        self.get = async_to_raw_response_wrapper(agents.get)
        self.create = async_to_raw_response_wrapper(agents.create)
        self.update = async_to_raw_response_wrapper(agents.update)
        self.compare = async_to_raw_response_wrapper(agents.compare)
        self.duplicate = async_to_raw_response_wrapper(agents.duplicate)
        self.archive = async_to_raw_response_wrapper(agents.archive)
        self.restore = async_to_raw_response_wrapper(agents.restore)
