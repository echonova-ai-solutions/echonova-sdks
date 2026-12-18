"""Agent conversations (the history of sessions on every channel) and test runs. Both are read-only."""

from __future__ import annotations

from datetime import datetime
from typing import Any

from typing_extensions import Unpack

from .. import _operations as ops
from .._base_client import RequestSpec
from .._pagination import AsyncPage, AsyncPageRequest, Page
from .._response import ApiResponse, async_to_raw_response_wrapper, to_raw_response_wrapper
from ..errors import UsageError
from ..types.agent_models import Conversation, ConversationDetail, Message, RecordingLink, TestRun, TestRunDetail
from ..types.params import RequestOptions
from ._base import (
    AgentRef,
    AsyncResource,
    SyncResource,
    _id,
    agent_id_of,
    compact,
    list_parser,
    model_parser,
    page_data,
)

__all__ = ["AgentConversations", "AgentTestRuns", "AsyncAgentConversations", "AsyncAgentTestRuns"]

Messages = list[Message]  # the resource's own list() hides the built-in in its annotations
TestRuns = list[TestRun]


def _list_spec(agent_id: AgentRef, offset: int | None, limit: int | None, options: RequestOptions) -> RequestSpec:
    return RequestSpec(
        ops.AGENT_CONVERSATIONS_LIST,
        path_params={"agentId": agent_id_of(agent_id)},
        query=compact(offset=offset, limit=limit),
        options=options,
    )


def _conversation_spec(
    op: ops.Operation, agent_id: AgentRef, session_id: str, options: RequestOptions, **kw: Any
) -> RequestSpec:
    path_params = {"agentId": agent_id_of(agent_id), "sessionId": _id(session_id, "session_id")}
    return RequestSpec(op, path_params=path_params, options=options, **kw)


def _before_text(before: str | datetime | None) -> str | None:
    if isinstance(before, datetime):
        if before.tzinfo is None:
            raise UsageError("before must have a time zone: pass an aware datetime or an ISO 8601 string")
        return before.isoformat()
    return before


def _transcript_spec(
    agent_id: AgentRef, session_id: str, limit: int | None, before: str | datetime | None, options: RequestOptions
) -> RequestSpec:
    query = compact(limit=limit, before=_before_text(before))
    return _conversation_spec(ops.AGENT_CONVERSATIONS_TRANSCRIPT, agent_id, session_id, options, query=query)


def _test_runs_spec(agent_id: AgentRef, limit: int | None, options: RequestOptions) -> RequestSpec:
    return RequestSpec(
        ops.AGENT_TEST_RUNS_LIST,
        path_params={"agentId": agent_id_of(agent_id)},
        query=compact(limit=limit),
        options=options,
    )


def _test_run_spec(agent_id: AgentRef, test_run_id: str, options: RequestOptions) -> RequestSpec:
    path_params = {"agentId": agent_id_of(agent_id), "testRunId": _id(test_run_id, "test_run_id")}
    return RequestSpec(ops.AGENT_TEST_RUNS_GET, path_params=path_params, options=options)


# --- Sync ---------------------------------------------------------------------------------------


class AgentConversations(SyncResource):
    def list(
        self,
        agent_id: AgentRef,
        *,
        offset: int | None = None,
        limit: int | None = None,
        **options: Unpack[RequestOptions],
    ) -> Page[Conversation]:
        """The agent's conversations on every channel, newest first; iterating the page continues. Needs agents:read."""

        def parse(response: ApiResponse) -> Page[Conversation]:
            items, total, raw = page_data(response, Conversation)
            return Page(
                items=items,
                total=total,
                offset=offset or 0,
                limit=limit,
                request_id=response.request_id,
                raw=raw,
                fetch=lambda next_offset: self.list(agent_id, offset=next_offset, limit=limit, **options),
            )

        return self._client._request(_list_spec(agent_id, offset, limit, options), parse)

    def get(self, agent_id: AgentRef, session_id: str, **options: Unpack[RequestOptions]) -> ConversationDetail:
        """A conversation with its numbers, variables, tags and workflow path. Needs agents:read.

        ``session_id`` is the ID of the session that made it.
        """
        spec = _conversation_spec(ops.AGENT_CONVERSATIONS_GET, agent_id, session_id, options)
        return self._client._request(spec, model_parser(ConversationDetail))

    def transcript(
        self,
        agent_id: AgentRef,
        session_id: str,
        *,
        limit: int | None = None,
        before: str | datetime | None = None,
        **options: Unpack[RequestOptions],
    ) -> Messages:
        """The conversation's newest ``limit`` messages, oldest first within the list. Needs agents:read.

        ``before`` is an ISO 8601 date-time, as text or a timezone-aware ``datetime``: only messages sent before
        it come back. To read the page before the one you have, pass the ``created_at`` of its oldest message.
        A naive ``datetime`` raises ``UsageError``.
        Text goes to the API as given; a ``datetime`` goes as its ``isoformat()``.
        """
        spec = _transcript_spec(agent_id, session_id, limit, before, options)
        return self._client._request(spec, list_parser(Message))

    def recording(self, agent_id: AgentRef, session_id: str, **options: Unpack[RequestOptions]) -> RecordingLink:
        """A signed link to the call recording, valid 15 minutes. Needs agents:read.

        The link is a credential: it is left out of ``repr()``. Ask again when it expires.
        """
        spec = _conversation_spec(ops.AGENT_CONVERSATIONS_RECORDING, agent_id, session_id, options)
        return self._client._request(spec, model_parser(RecordingLink))


class AgentTestRuns(SyncResource):
    def list(self, agent_id: AgentRef, *, limit: int | None = None, **options: Unpack[RequestOptions]) -> TestRuns:
        """The latest ``limit`` test runs (2 by default, at most 10), newest first, as a list.

        There is no paging. Needs agents:read.
        """
        return self._client._request(_test_runs_spec(agent_id, limit, options), list_parser(TestRun))

    def get(self, agent_id: AgentRef, test_run_id: str, **options: Unpack[RequestOptions]) -> TestRunDetail:
        """A test run with its messages, oldest first. Needs agents:read."""
        return self._client._request(_test_run_spec(agent_id, test_run_id, options), model_parser(TestRunDetail))


# --- Async --------------------------------------------------------------------------------------


class AsyncAgentConversations(AsyncResource):
    def list(
        self,
        agent_id: AgentRef,
        *,
        offset: int | None = None,
        limit: int | None = None,
        **options: Unpack[RequestOptions],
    ) -> AsyncPageRequest[Conversation]:
        """The agent's conversations, newest first; await a page or ``async for``. Needs agents:read."""

        def parse(response: ApiResponse) -> AsyncPage[Conversation]:
            items, total, raw = page_data(response, Conversation)
            return AsyncPage(
                items=items,
                total=total,
                offset=offset or 0,
                limit=limit,
                request_id=response.request_id,
                raw=raw,
                fetch=lambda next_offset: self.list(agent_id, offset=next_offset, limit=limit, **options),
            )

        spec = _list_spec(agent_id, offset, limit, options)
        return AsyncPageRequest(lambda: self._client._request(spec, parse))

    async def get(self, agent_id: AgentRef, session_id: str, **options: Unpack[RequestOptions]) -> ConversationDetail:
        """A conversation with its numbers, variables, tags and workflow path. Needs agents:read.

        ``session_id`` is the ID of the session that made it.
        """
        spec = _conversation_spec(ops.AGENT_CONVERSATIONS_GET, agent_id, session_id, options)
        return await self._client._request(spec, model_parser(ConversationDetail))

    async def transcript(
        self,
        agent_id: AgentRef,
        session_id: str,
        *,
        limit: int | None = None,
        before: str | datetime | None = None,
        **options: Unpack[RequestOptions],
    ) -> Messages:
        """The conversation's newest ``limit`` messages, oldest first within the list. Needs agents:read.

        ``before`` is an ISO 8601 date-time, as text or a timezone-aware ``datetime``: only messages sent before
        it come back. To read the page before the one you have, pass the ``created_at`` of its oldest message.
        A naive ``datetime`` raises ``UsageError``.
        Text goes to the API as given; a ``datetime`` goes as its ``isoformat()``.
        """
        spec = _transcript_spec(agent_id, session_id, limit, before, options)
        return await self._client._request(spec, list_parser(Message))

    async def recording(self, agent_id: AgentRef, session_id: str, **options: Unpack[RequestOptions]) -> RecordingLink:
        """A signed link to the call recording, valid 15 minutes. Needs agents:read.

        The link is a credential: it is left out of ``repr()``. Ask again when it expires.
        """
        spec = _conversation_spec(ops.AGENT_CONVERSATIONS_RECORDING, agent_id, session_id, options)
        return await self._client._request(spec, model_parser(RecordingLink))


class AsyncAgentTestRuns(AsyncResource):
    async def list(
        self, agent_id: AgentRef, *, limit: int | None = None, **options: Unpack[RequestOptions]
    ) -> TestRuns:
        """The latest ``limit`` test runs (2 by default, at most 10), newest first, as a list.

        There is no paging. Needs agents:read.
        """
        return await self._client._request(_test_runs_spec(agent_id, limit, options), list_parser(TestRun))

    async def get(self, agent_id: AgentRef, test_run_id: str, **options: Unpack[RequestOptions]) -> TestRunDetail:
        """A test run with its messages, oldest first. Needs agents:read."""
        spec = _test_run_spec(agent_id, test_run_id, options)
        return await self._client._request(spec, model_parser(TestRunDetail))


# --- Raw responses ------------------------------------------------------------------------------


class AgentConversationsWithRawResponse:
    def __init__(self, conversations: AgentConversations) -> None:
        self.list = to_raw_response_wrapper(conversations.list)
        self.get = to_raw_response_wrapper(conversations.get)
        self.transcript = to_raw_response_wrapper(conversations.transcript)
        self.recording = to_raw_response_wrapper(conversations.recording)


class AgentTestRunsWithRawResponse:
    def __init__(self, test_runs: AgentTestRuns) -> None:
        self.list = to_raw_response_wrapper(test_runs.list)
        self.get = to_raw_response_wrapper(test_runs.get)


class AsyncAgentConversationsWithRawResponse:
    def __init__(self, conversations: AsyncAgentConversations) -> None:
        self.list = async_to_raw_response_wrapper(conversations.list)
        self.get = async_to_raw_response_wrapper(conversations.get)
        self.transcript = async_to_raw_response_wrapper(conversations.transcript)
        self.recording = async_to_raw_response_wrapper(conversations.recording)


class AsyncAgentTestRunsWithRawResponse:
    def __init__(self, test_runs: AsyncAgentTestRuns) -> None:
        self.list = async_to_raw_response_wrapper(test_runs.list)
        self.get = async_to_raw_response_wrapper(test_runs.get)
