"""An agent's workflow: read the draft, save it, publish it, discard it or remove it."""

from __future__ import annotations

import json
from collections.abc import Mapping
from typing import Any

from typing_extensions import Unpack

from .. import _operations as ops
from .._base_client import RequestSpec
from .._response import async_to_raw_response_wrapper, to_raw_response_wrapper
from ..errors import UsageError
from ..types.agent_models import Workflow, WorkflowPublishResult, WorkflowRemoved
from ..types.params import RequestOptions
from ._base import AgentRef, AsyncResource, SyncResource, agent_id_of, model_parser

__all__ = ["AgentWorkflow", "AsyncAgentWorkflow"]

_PARSE = model_parser(Workflow)


def _spec(
    op: ops.Operation, agent_id: AgentRef, options: RequestOptions, body: dict[str, Any] | None = None
) -> RequestSpec:
    return RequestSpec(op, path_params={"agentId": agent_id_of(agent_id)}, json=body, options=options)


def _refuse_non_string_keys(document: Mapping[str, Any]) -> None:
    """json.dumps would turn an int, bool or None key into text: refuse it, as the Dart SDK does."""
    pending: list[Any] = [document]  # a stack, not recursion: a deep document must not overflow it
    seen: set[int] = set()  # a container that holds itself is left to json.dumps, which reports it
    while pending:
        value = pending.pop()
        if isinstance(value, (Mapping, list, tuple)):
            if id(value) in seen:
                continue
            seen.add(id(value))
        if isinstance(value, Mapping):
            for key, item in value.items():
                if not isinstance(key, str):
                    raise UsageError(
                        "document must hold only JSON values: a map whose keys are not all strings "
                        f"(got {type(key).__name__})"
                    )
                pending.append(item)
        elif isinstance(value, (list, tuple)):
            pending.extend(value)


def _draft_body(document: Mapping[str, Any], revision: int) -> dict[str, Any]:
    """The document as compact JSON text, keys and values as written: they are the caller's data, not field names."""
    if not isinstance(document, Mapping):
        raise UsageError(f"document must be a dict, got {type(document).__name__}")
    _refuse_non_string_keys(document)
    try:
        text = json.dumps(dict(document), separators=(",", ":"), ensure_ascii=False, allow_nan=False)
    except (TypeError, ValueError, RecursionError) as error:
        raise UsageError(f"document must hold only JSON values: {error}") from None
    return {"document": text, "revision": revision}


# --- Sync ---------------------------------------------------------------------------------------


class AgentWorkflow(SyncResource):
    def get(self, agent_id: AgentRef, **options: Unpack[RequestOptions]) -> Workflow:
        """The workflow draft as a dict (``document``), its ``revision``, and the published version.

        An agent with no workflow gives ``document`` None and ``revision`` 0. Needs agents:read.
        """
        return self._client._request(_spec(ops.AGENT_WORKFLOW_GET, agent_id, options), _PARSE)

    def save_draft(
        self, agent_id: AgentRef, document: Mapping[str, Any], *, revision: int, **options: Unpack[RequestOptions]
    ) -> Workflow:
        """Replace the draft with ``document`` (``workflow.nodes``, ``workflow.edges``, ``dynamic_variables``).

        ``revision`` is the one you last read with ``get()`` (0 for a new workflow). If the draft
        changed since, ``ConflictError`` is raised ("The workflow was changed elsewhere, reload and
        try again") and nothing is saved: read it again and reapply your change. The document is
        sent as JSON text, as written; the API checks it fully at ``publish()``. Calls keep running
        the published version until you publish. A value JSON can't hold (NaN, infinity, dates and
        other non-JSON types, or nesting too deep) raises ``UsageError`` and nothing is sent. Needs
        agents:write. A lost response is not retried, because the draft may have been saved.
        """
        spec = _spec(ops.AGENT_WORKFLOW_SAVE_DRAFT, agent_id, options, _draft_body(document, revision))
        return self._client._request(spec, _PARSE)

    def publish(self, agent_id: AgentRef, *, revision: int, **options: Unpack[RequestOptions]) -> WorkflowPublishResult:
        """Check the draft and make it the version new calls run; calls already running keep theirs.

        ``revision`` is the draft revision you checked. If the draft changed since,
        ``ConflictError`` is raised ("The workflow was changed elsewhere, reload and try again") and
        nothing is published. A finding with level ``error`` gives ``published`` False and changes
        nothing. Needs agents:write. A lost response is not retried, because it may have been published.
        """
        spec = _spec(ops.AGENT_WORKFLOW_PUBLISH, agent_id, options, {"revision": revision})
        return self._client._request(spec, model_parser(WorkflowPublishResult))

    def discard(self, agent_id: AgentRef, **options: Unpack[RequestOptions]) -> Workflow:
        """Set the draft back to the published version; with nothing published, the workflow is removed.

        Needs agents:write. A lost response is not retried, because the draft may have been discarded.
        """
        return self._client._request(_spec(ops.AGENT_WORKFLOW_DISCARD, agent_id, options), _PARSE)

    def remove(self, agent_id: AgentRef, **options: Unpack[RequestOptions]) -> WorkflowRemoved:
        """Remove the draft, the published version and their history; new calls run without a workflow.

        Removing when there is none succeeds too. Needs agents:write.
        """
        return self._client._request(_spec(ops.AGENT_WORKFLOW_REMOVE, agent_id, options), model_parser(WorkflowRemoved))


# --- Async --------------------------------------------------------------------------------------


class AsyncAgentWorkflow(AsyncResource):
    async def get(self, agent_id: AgentRef, **options: Unpack[RequestOptions]) -> Workflow:
        """The workflow draft as a dict (``document``), its ``revision``, and the published version.

        An agent with no workflow gives ``document`` None and ``revision`` 0. Needs agents:read.
        """
        return await self._client._request(_spec(ops.AGENT_WORKFLOW_GET, agent_id, options), _PARSE)

    async def save_draft(
        self, agent_id: AgentRef, document: Mapping[str, Any], *, revision: int, **options: Unpack[RequestOptions]
    ) -> Workflow:
        """Replace the draft with ``document`` (``workflow.nodes``, ``workflow.edges``, ``dynamic_variables``).

        ``revision`` is the one you last read with ``get()`` (0 for a new workflow). If the draft
        changed since, ``ConflictError`` is raised ("The workflow was changed elsewhere, reload and
        try again") and nothing is saved: read it again and reapply your change. The document is
        sent as JSON text, as written; the API checks it fully at ``publish()``. Calls keep running
        the published version until you publish. A value JSON can't hold (NaN, infinity, dates and
        other non-JSON types, or nesting too deep) raises ``UsageError`` and nothing is sent. Needs
        agents:write. A lost response is not retried, because the draft may have been saved.
        """
        spec = _spec(ops.AGENT_WORKFLOW_SAVE_DRAFT, agent_id, options, _draft_body(document, revision))
        return await self._client._request(spec, _PARSE)

    async def publish(
        self, agent_id: AgentRef, *, revision: int, **options: Unpack[RequestOptions]
    ) -> WorkflowPublishResult:
        """Check the draft and make it the version new calls run; calls already running keep theirs.

        ``revision`` is the draft revision you checked. If the draft changed since,
        ``ConflictError`` is raised ("The workflow was changed elsewhere, reload and try again") and
        nothing is published. A finding with level ``error`` gives ``published`` False and changes
        nothing. Needs agents:write. A lost response is not retried, because it may have been published.
        """
        spec = _spec(ops.AGENT_WORKFLOW_PUBLISH, agent_id, options, {"revision": revision})
        return await self._client._request(spec, model_parser(WorkflowPublishResult))

    async def discard(self, agent_id: AgentRef, **options: Unpack[RequestOptions]) -> Workflow:
        """Set the draft back to the published version; with nothing published, the workflow is removed.

        Needs agents:write. A lost response is not retried, because the draft may have been discarded.
        """
        return await self._client._request(_spec(ops.AGENT_WORKFLOW_DISCARD, agent_id, options), _PARSE)

    async def remove(self, agent_id: AgentRef, **options: Unpack[RequestOptions]) -> WorkflowRemoved:
        """Remove the draft, the published version and their history; new calls run without a workflow.

        Removing when there is none succeeds too. Needs agents:write.
        """
        spec = _spec(ops.AGENT_WORKFLOW_REMOVE, agent_id, options)
        return await self._client._request(spec, model_parser(WorkflowRemoved))


# --- Raw responses ------------------------------------------------------------------------------


class AgentWorkflowWithRawResponse:
    def __init__(self, workflow: AgentWorkflow) -> None:
        self.get = to_raw_response_wrapper(workflow.get)
        self.save_draft = to_raw_response_wrapper(workflow.save_draft)
        self.publish = to_raw_response_wrapper(workflow.publish)
        self.discard = to_raw_response_wrapper(workflow.discard)
        self.remove = to_raw_response_wrapper(workflow.remove)


class AsyncAgentWorkflowWithRawResponse:
    def __init__(self, workflow: AsyncAgentWorkflow) -> None:
        self.get = async_to_raw_response_wrapper(workflow.get)
        self.save_draft = async_to_raw_response_wrapper(workflow.save_draft)
        self.publish = async_to_raw_response_wrapper(workflow.publish)
        self.discard = async_to_raw_response_wrapper(workflow.discard)
        self.remove = async_to_raw_response_wrapper(workflow.remove)
