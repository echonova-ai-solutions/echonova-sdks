"""Shared pieces of the resource classes."""

from __future__ import annotations

from collections.abc import Callable, Mapping
from dataclasses import replace
from typing import TYPE_CHECKING, Any, Protocol, TypeVar

from .._core._envelope import MalformedEnvelopeError
from .._response import ApiResponse
from ..errors import UsageError
from ..types._base import Model, to_int
from ..types.models import DeleteResult

if TYPE_CHECKING:
    from .._client import AsyncEchoNova, EchoNova

M = TypeVar("M", bound=Model)


class HasId(Protocol):
    @property
    def id(self) -> str: ...


JobRef = str | HasId
"""A job ID, or any job object: ``JobInitiated``, ``TtsJob``, ``SttResult``, ..."""

AgentRef = str | HasId
"""An agent ID, or any agent object: ``Agent``, ``AgentSummary``, ..."""


def _id(value: object, name: str) -> str:
    """A non-empty string, trimmed: ``name`` is the parameter's name in the error."""
    if not isinstance(value, str) or not value.strip():
        raise UsageError(f"{name} must be a non-empty string")
    return value.strip()


def list_parser(model: type[M]) -> Callable[[ApiResponse], list[M]]:
    """Parse a result that is a plain JSON array of ``model`` objects."""

    def parse(response: ApiResponse) -> list[M]:
        if not isinstance(response.data, list):
            raise MalformedEnvelopeError(f"expected a list of {model.__name__}")
        return [model._from_json(item, request_id=response.request_id) for item in response.data]

    return parse


def agent_id_of(agent: AgentRef) -> str:
    """Accept an agent ID or any agent object, as ``job_id_of`` does for jobs."""
    value = agent if isinstance(agent, str) else getattr(agent, "id", None)
    if not isinstance(value, str) or not value.strip():
        raise UsageError("expected an agent ID or an agent object")
    return value.strip()


class SyncResource:
    def __init__(self, client: EchoNova) -> None:
        self._client = client


class AsyncResource:
    def __init__(self, client: AsyncEchoNova) -> None:
        self._client = client


def model_parser(model: type[M]) -> Callable[[ApiResponse], M]:
    def parse(response: ApiResponse) -> M:
        return model._from_json(response.data, request_id=response.request_id)

    return parse


def result_from_job(model: type[M]) -> Callable[[ApiResponse], M]:
    """A synchronous call's result, built from its completed job after a ``202 Processing`` (ADR 0014).

    It is the type a ``200`` returns: ``.raw`` is the job's JSON plus ``jobId`` (the job's ``id``),
    and ``request_id`` is the last poll's.
    """

    def parse(response: ApiResponse) -> M:
        data = response.data
        fields = {"jobId": data.get("id"), **data} if isinstance(data, dict) else data
        return model._from_json(fields, request_id=response.request_id)

    return parse


def parse_delete(response: ApiResponse) -> DeleteResult:
    result = DeleteResult._from_json(response.data, request_id=response.request_id)
    return replace(result, already_deleted=True) if response.already_deleted else result


def page_data(response: ApiResponse, model: type[M]) -> tuple[list[M], int | None, dict[str, Any]]:
    data = response.data
    if not isinstance(data, dict) or not isinstance(data.get("items"), list):
        raise MalformedEnvelopeError("expected a list result with items and total")
    items = [model._from_json(item, request_id=response.request_id) for item in data["items"]]
    return items, to_int(data.get("total")), data


def compact(**values: Any) -> dict[str, Any]:
    """Only the values the caller set: the API treats a missing field as its default."""
    return {key: value for key, value in values.items() if value is not None}


def _camel(name: str) -> str:
    """``system_prompt`` -> ``systemPrompt``: the inverse of the snake_case names in ``spec/mapping.json``."""
    head, *rest = name.split("_")
    return head + "".join(part[:1].upper() + part[1:] for part in rest)


def api_body(
    params: Mapping[str, Any],
    *,
    keep_as_is: frozenset[str] = frozenset(),
) -> dict[str, Any]:
    """A camelCase JSON body from snake_case parameters, at every depth.

    A top-level ``None`` is an argument the caller didn't set, so it is left out. A ``None`` inside
    a dict or a list was put there on purpose and is sent as JSON null: ``settings={"limits":
    {"concurrency_limit": None}}`` sends ``"concurrencyLimit": null``, which removes the cap.
    The values of the keys in ``keep_as_is`` (free-form maps such as headers) are sent as given:
    their own keys are data, not field names. A key matches in its snake_case or camelCase form.
    A key that isn't a string raises ``UsageError``.
    """

    def convert_map(values: Mapping[str, Any], *, top: bool) -> dict[str, Any]:
        body: dict[str, Any] = {}
        for key, value in values.items():
            if not isinstance(key, str):
                raise UsageError(f"parameter names must be strings, got {type(key).__name__}")
            if value is None and top:
                continue
            api = _camel(key)
            if key in keep_as_is or _camel(key) in keep_as_is:
                body[api] = dict(value) if isinstance(value, Mapping) else value
            else:
                body[api] = convert(value)
        return body

    def convert(value: Any) -> Any:
        if isinstance(value, Mapping):
            return convert_map(value, top=False)
        if isinstance(value, (list, tuple)):
            return [convert(item) for item in value]
        return value

    return convert_map(params, top=True)
