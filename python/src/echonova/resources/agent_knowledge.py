"""An agent's knowledge: the sources it answers from, and how it searches them."""

from __future__ import annotations

from typing import Any, Literal

from typing_extensions import Unpack

from .. import _operations as ops
from .._base_client import RequestSpec
from .._response import async_to_raw_response_wrapper, to_raw_response_wrapper
from ..types.agent_models import KnowledgeItem, RagSettings
from ..types.params import RequestOptions
from ._base import AgentRef, AsyncResource, SyncResource, agent_id_of, api_body, list_parser, model_parser

__all__ = ["AgentKnowledge", "AsyncAgentKnowledge"]

KnowledgeItems = list[KnowledgeItem]  # the resource's own list() hides the built-in in its annotations
WebKnowledgeType = Literal["single_url", "website"] | str


def _spec(op: ops.Operation, agent_id: AgentRef, options: RequestOptions, **fields: Any) -> RequestSpec:
    body = api_body(fields) if fields else None
    return RequestSpec(op, path_params={"agentId": agent_id_of(agent_id)}, json=body, options=options)


# --- Sync ---------------------------------------------------------------------------------------


class AgentKnowledge(SyncResource):
    def list(self, agent_id: AgentRef, **options: Unpack[RequestOptions]) -> KnowledgeItems:
        """The folders and sources the agent answers from, with each source's indexing status. Needs agents:read."""
        return self._client._request(_spec(ops.AGENT_KNOWLEDGE_LIST, agent_id, options), list_parser(KnowledgeItem))

    def add_text(
        self, agent_id: AgentRef, *, name: str, content: str, **options: Unpack[RequestOptions]
    ) -> KnowledgeItem:
        """Add a text source to the workspace knowledge and to this agent. Needs agents:write.

        It is indexed in the background: ``list()`` shows its status. Indexing uses workspace
        credits, and an API key's credit limit doesn't cap it.
        """
        spec = _spec(ops.AGENT_KNOWLEDGE_ADD_TEXT, agent_id, options, name=name, content=content)
        return self._client._request(spec, model_parser(KnowledgeItem))

    def add_web(
        self,
        agent_id: AgentRef,
        *,
        url: str,
        name: str | None = None,
        type: WebKnowledgeType | None = None,
        depth: int | None = None,
        max_urls: int | None = None,
        **options: Unpack[RequestOptions],
    ) -> KnowledgeItem:
        """Add a public https page, or a site crawled from it, to the workspace knowledge and to this agent.

        Needs agents:write. ``type``: ``single_url`` (the API's default) reads one page; ``website``
        follows links from it, ``depth`` links deep and up to ``max_urls`` pages. Without ``name`` the
        source is named after the URL. It is read in the background and never re-crawled: ``list()``
        shows its status. Indexing uses workspace credits, and an API key's credit limit doesn't cap it.
        """
        spec = _spec(
            ops.AGENT_KNOWLEDGE_ADD_WEB,
            agent_id,
            options,
            url=url,
            name=name,
            type=type,
            depth=depth,
            max_urls=max_urls,
        )
        return self._client._request(spec, model_parser(KnowledgeItem))

    def set_rag(
        self,
        agent_id: AgentRef,
        *,
        enabled: bool,
        top_k: int | None = None,
        min_similarity: float | None = None,
        **options: Unpack[RequestOptions],
    ) -> RagSettings:
        """Turn answering from knowledge on or off, and set how it searches. Needs agents:write.

        ``top_k`` is how many passages it reads for each answer; ``min_similarity`` (0 to 1) how close a
        passage must be to the question. Left out, they keep their value. A lost response is not
        retried, because the change may have been made.
        """
        spec = _spec(
            ops.AGENT_KNOWLEDGE_SET_RAG, agent_id, options, enabled=enabled, top_k=top_k, min_similarity=min_similarity
        )
        return self._client._request(spec, model_parser(RagSettings))


# --- Async --------------------------------------------------------------------------------------


class AsyncAgentKnowledge(AsyncResource):
    async def list(self, agent_id: AgentRef, **options: Unpack[RequestOptions]) -> KnowledgeItems:
        """The folders and sources the agent answers from, with each source's indexing status. Needs agents:read."""
        spec = _spec(ops.AGENT_KNOWLEDGE_LIST, agent_id, options)
        return await self._client._request(spec, list_parser(KnowledgeItem))

    async def add_text(
        self, agent_id: AgentRef, *, name: str, content: str, **options: Unpack[RequestOptions]
    ) -> KnowledgeItem:
        """Add a text source to the workspace knowledge and to this agent. Needs agents:write.

        It is indexed in the background: ``list()`` shows its status. Indexing uses workspace
        credits, and an API key's credit limit doesn't cap it.
        """
        spec = _spec(ops.AGENT_KNOWLEDGE_ADD_TEXT, agent_id, options, name=name, content=content)
        return await self._client._request(spec, model_parser(KnowledgeItem))

    async def add_web(
        self,
        agent_id: AgentRef,
        *,
        url: str,
        name: str | None = None,
        type: WebKnowledgeType | None = None,
        depth: int | None = None,
        max_urls: int | None = None,
        **options: Unpack[RequestOptions],
    ) -> KnowledgeItem:
        """Add a public https page, or a site crawled from it, to the workspace knowledge and to this agent.

        Needs agents:write. ``type``: ``single_url`` (the API's default) reads one page; ``website``
        follows links from it, ``depth`` links deep and up to ``max_urls`` pages. Without ``name`` the
        source is named after the URL. It is read in the background and never re-crawled: ``list()``
        shows its status. Indexing uses workspace credits, and an API key's credit limit doesn't cap it.
        """
        spec = _spec(
            ops.AGENT_KNOWLEDGE_ADD_WEB,
            agent_id,
            options,
            url=url,
            name=name,
            type=type,
            depth=depth,
            max_urls=max_urls,
        )
        return await self._client._request(spec, model_parser(KnowledgeItem))

    async def set_rag(
        self,
        agent_id: AgentRef,
        *,
        enabled: bool,
        top_k: int | None = None,
        min_similarity: float | None = None,
        **options: Unpack[RequestOptions],
    ) -> RagSettings:
        """Turn answering from knowledge on or off, and set how it searches. Needs agents:write.

        ``top_k`` is how many passages it reads for each answer; ``min_similarity`` (0 to 1) how close a
        passage must be to the question. Left out, they keep their value. A lost response is not
        retried, because the change may have been made.
        """
        spec = _spec(
            ops.AGENT_KNOWLEDGE_SET_RAG, agent_id, options, enabled=enabled, top_k=top_k, min_similarity=min_similarity
        )
        return await self._client._request(spec, model_parser(RagSettings))


# --- Raw responses ------------------------------------------------------------------------------


class AgentKnowledgeWithRawResponse:
    def __init__(self, knowledge: AgentKnowledge) -> None:
        self.list = to_raw_response_wrapper(knowledge.list)
        self.add_text = to_raw_response_wrapper(knowledge.add_text)
        self.add_web = to_raw_response_wrapper(knowledge.add_web)
        self.set_rag = to_raw_response_wrapper(knowledge.set_rag)


class AsyncAgentKnowledgeWithRawResponse:
    def __init__(self, knowledge: AsyncAgentKnowledge) -> None:
        self.list = async_to_raw_response_wrapper(knowledge.list)
        self.add_text = async_to_raw_response_wrapper(knowledge.add_text)
        self.add_web = async_to_raw_response_wrapper(knowledge.add_web)
        self.set_rag = async_to_raw_response_wrapper(knowledge.set_rag)
