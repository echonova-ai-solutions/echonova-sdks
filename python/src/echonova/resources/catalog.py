"""What an agent can be built from: the voices it can speak with and the language models it can think with."""

from __future__ import annotations

from typing_extensions import Unpack

from .. import _operations as ops
from .._base_client import RequestSpec
from .._pagination import AsyncPage, AsyncPageRequest, Page
from .._response import ApiResponse, async_to_raw_response_wrapper, to_raw_response_wrapper
from ..types.agent_models import AgentVoice, LlmEstimate, LlmModel
from ..types.params import RequestOptions
from ._base import AsyncResource, SyncResource, compact, list_parser, model_parser, page_data

__all__ = ["AgentVoices", "AsyncAgentVoices", "AsyncLlm", "Llm"]

LlmModels = list[LlmModel]
_MODELS = list_parser(LlmModel)
_ESTIMATE = model_parser(LlmEstimate)


def _voices_spec(
    offset: int | None,
    limit: int | None,
    dialect: str | None,
    gender: str | None,
    q: str | None,
    options: RequestOptions,
) -> RequestSpec:
    query = compact(offset=offset, limit=limit, dialect=dialect, gender=gender, q=q)
    return RequestSpec(ops.AGENT_VOICES_LIST, query=query, options=options)


def _estimate_spec(model: str, options: RequestOptions) -> RequestSpec:
    return RequestSpec(ops.LLM_ESTIMATE, query={"model": model}, options=options)


# --- Sync ---------------------------------------------------------------------------------------


class AgentVoices(SyncResource):
    def list(
        self,
        *,
        offset: int | None = None,
        limit: int | None = None,
        dialect: str | None = None,
        gender: str | None = None,
        q: str | None = None,
        **options: Unpack[RequestOptions],
    ) -> Page[AgentVoice]:
        """The active EchoNova voices and this workspace's cloned voices. Needs agents:read.

        Pass a voice's ``id`` as ``voice_id`` in an agent's ``voices``. ``dialect``, ``gender`` and
        ``q`` (part of the name) narrow the list; the dialects are the ones the API knows, so read
        them from the voices themselves. Iterating the page continues through the next pages.
        """

        def parse(response: ApiResponse) -> Page[AgentVoice]:
            items, total, raw = page_data(response, AgentVoice)
            return Page(
                items=items,
                total=total,
                offset=offset or 0,
                limit=limit,
                request_id=response.request_id,
                raw=raw,
                fetch=lambda next_offset: self.list(
                    offset=next_offset, limit=limit, dialect=dialect, gender=gender, q=q, **options
                ),
            )

        return self._client._request(_voices_spec(offset, limit, dialect, gender, q, options), parse)


class Llm(SyncResource):
    def models(self, **options: Unpack[RequestOptions]) -> LlmModels:
        """The language models an agent can think with. Needs agents:read.

        Pass a model's ``model`` as ``llm_model`` when you create or update an agent, or to ``estimate()``.
        """
        return self._client._request(RequestSpec(ops.LLM_MODELS, options=options), _MODELS)

    def estimate(self, *, model: str, **options: Unpack[RequestOptions]) -> LlmEstimate:
        """What one model costs this workspace in credits: per minute of a voice call and per million tokens.

        Prices are None when the workspace has no usable rate card. Needs agents:read.
        """
        return self._client._request(_estimate_spec(model, options), _ESTIMATE)


# --- Async --------------------------------------------------------------------------------------


class AsyncAgentVoices(AsyncResource):
    def list(
        self,
        *,
        offset: int | None = None,
        limit: int | None = None,
        dialect: str | None = None,
        gender: str | None = None,
        q: str | None = None,
        **options: Unpack[RequestOptions],
    ) -> AsyncPageRequest[AgentVoice]:
        """The active EchoNova voices and this workspace's cloned voices. Needs agents:read.

        Pass a voice's ``id`` as ``voice_id`` in an agent's ``voices``. ``dialect``, ``gender`` and
        ``q`` (part of the name) narrow the list. ``await`` for one page, or ``async for`` over all.
        """

        def parse(response: ApiResponse) -> AsyncPage[AgentVoice]:
            items, total, raw = page_data(response, AgentVoice)
            return AsyncPage(
                items=items,
                total=total,
                offset=offset or 0,
                limit=limit,
                request_id=response.request_id,
                raw=raw,
                fetch=lambda next_offset: self.list(
                    offset=next_offset, limit=limit, dialect=dialect, gender=gender, q=q, **options
                ),
            )

        spec = _voices_spec(offset, limit, dialect, gender, q, options)
        return AsyncPageRequest(lambda: self._client._request(spec, parse))


class AsyncLlm(AsyncResource):
    async def models(self, **options: Unpack[RequestOptions]) -> LlmModels:
        """The language models an agent can think with. Needs agents:read.

        Pass a model's ``model`` as ``llm_model`` when you create or update an agent, or to ``estimate()``.
        """
        return await self._client._request(RequestSpec(ops.LLM_MODELS, options=options), _MODELS)

    async def estimate(self, *, model: str, **options: Unpack[RequestOptions]) -> LlmEstimate:
        """What one model costs this workspace in credits: per minute of a voice call and per million tokens.

        Prices are None when the workspace has no usable rate card. Needs agents:read.
        """
        return await self._client._request(_estimate_spec(model, options), _ESTIMATE)


# --- Raw responses ------------------------------------------------------------------------------


class AgentVoicesWithRawResponse:
    def __init__(self, voices: AgentVoices) -> None:
        self.list = to_raw_response_wrapper(voices.list)


class AsyncAgentVoicesWithRawResponse:
    def __init__(self, voices: AsyncAgentVoices) -> None:
        self.list = async_to_raw_response_wrapper(voices.list)


class LlmWithRawResponse:
    def __init__(self, llm: Llm) -> None:
        self.models = to_raw_response_wrapper(llm.models)
        self.estimate = to_raw_response_wrapper(llm.estimate)


class AsyncLlmWithRawResponse:
    def __init__(self, llm: AsyncLlm) -> None:
        self.models = async_to_raw_response_wrapper(llm.models)
        self.estimate = async_to_raw_response_wrapper(llm.estimate)
