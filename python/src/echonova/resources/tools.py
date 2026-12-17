"""Workspace tools (webhook and OpenAPI), and the vault's secrets and auth connections they refer to by ID.

Every call needs the tools:write scope on the key, reads included.
"""

from __future__ import annotations

from collections.abc import Callable, Mapping, Sequence
from typing import Any

from typing_extensions import Unpack

from .. import _operations as ops
from .._base_client import RequestSpec
from .._pagination import AsyncPage, AsyncPageRequest, Page
from .._polling import check_wait_timeout
from .._response import ApiResponse, async_to_raw_response_wrapper, to_raw_response_wrapper
from ..types.agent_models import AuthConnection, OpenApiPreview, Secret, Tool
from ..types.agent_params import OperationEditInput, WebhookInput
from ..types.params import RequestOptions
from ._base import AsyncResource, M, SyncResource, _id, api_body, compact, model_parser, page_data

__all__ = [
    "AsyncAuthConnections",
    "AsyncSecrets",
    "AsyncTools",
    "AuthConnections",
    "Secrets",
    "Tools",
]

# The inline OpenAPI document is free-form (``additionalProperties`` in the schema): its keys are data.
_OPENAPI_KEEP_AS_IS = frozenset({"spec"})


def _list_spec(op: ops.Operation, offset: int | None, limit: int | None, options: RequestOptions) -> RequestSpec:
    return RequestSpec(op, query=compact(offset=offset, limit=limit), options=options)


def _create_spec(
    op: ops.Operation,
    idempotency_key: str | None,
    wait_timeout: float | None,
    options: RequestOptions,
    fields: Mapping[str, Any],
    keep_as_is: frozenset[str] = frozenset(),
) -> RequestSpec:
    return RequestSpec(
        op,
        json=api_body(fields, keep_as_is=keep_as_is),
        options=options,
        idempotency_key=idempotency_key,
        in_progress_wait=check_wait_timeout(wait_timeout),
    )


def _get_spec(tool_id: str, options: RequestOptions) -> RequestSpec:
    return RequestSpec(ops.TOOLS_GET, path_params={"toolId": _id(tool_id, "tool_id")}, options=options)


def _preview_spec(
    spec: Mapping[str, Any] | None, url: str | None, base_url_override: str | None, options: RequestOptions
) -> RequestSpec:
    fields = {"spec": spec, "url": url, "base_url_override": base_url_override}
    return RequestSpec(
        ops.TOOLS_PREVIEW_OPENAPI, json=api_body(fields, keep_as_is=_OPENAPI_KEEP_AS_IS), options=options
    )


def _page_parser(
    model: type[M], offset: int | None, limit: int | None, fetch: Callable[[int], Page[M]]
) -> Callable[[ApiResponse], Page[M]]:
    def parse(response: ApiResponse) -> Page[M]:
        items, total, raw = page_data(response, model)
        return Page(
            items=items,
            total=total,
            offset=offset or 0,
            limit=limit,
            request_id=response.request_id,
            raw=raw,
            fetch=fetch,
        )

    return parse


def _async_page_parser(
    model: type[M], offset: int | None, limit: int | None, fetch: Callable[[int], AsyncPageRequest[M]]
) -> Callable[[ApiResponse], AsyncPage[M]]:
    def parse(response: ApiResponse) -> AsyncPage[M]:
        items, total, raw = page_data(response, model)
        return AsyncPage(
            items=items,
            total=total,
            offset=offset or 0,
            limit=limit,
            request_id=response.request_id,
            raw=raw,
            fetch=fetch,
        )

    return parse


# --- Sync ---------------------------------------------------------------------------------------


class Tools(SyncResource):
    def list(
        self, *, offset: int | None = None, limit: int | None = None, **options: Unpack[RequestOptions]
    ) -> Page[Tool]:
        """The workspace's tools; iterating the page continues through the next pages. Needs tools:write.

        Tools show their URLs and the secret and connection IDs they use, never secret values.
        """
        parse = _page_parser(
            Tool, offset, limit, lambda next_offset: self.list(offset=next_offset, limit=limit, **options)
        )
        return self._client._request(_list_spec(ops.TOOLS_LIST, offset, limit, options), parse)

    def get(self, tool_id: str, **options: Unpack[RequestOptions]) -> Tool:
        """Get one workspace tool. Needs tools:write."""
        return self._client._request(_get_spec(tool_id, options), model_parser(Tool))

    def create_webhook(
        self,
        *,
        name: str,
        webhook: WebhookInput,
        description: str | None = None,
        idempotency_key: str | None = None,
        wait_timeout: float | None = None,
        **options: Unpack[RequestOptions],
    ) -> Tool:
        """Create a tool that calls one public https URL with the parameters you describe. Needs tools:write.

        ``name`` must be unique in the workspace. Secret header values and auth connections are
        referenced by ID, from ``secrets.list()`` and ``auth_connections.list()``; plain values that
        look like credentials are refused. The API can't delete tools.

        Every call sends an Idempotency-Key, so a lost response is retried without making a second
        tool; pass your own ``idempotency_key`` to repeat a create yourself. ``wait_timeout`` works as
        in ``agents.create()``.
        """
        fields = {"name": name, "description": description, "webhook": webhook}
        spec = _create_spec(ops.TOOLS_CREATE_WEBHOOK, idempotency_key, wait_timeout, options, fields)
        return self._client._request(spec, model_parser(Tool))

    def create_openapi(
        self,
        *,
        name: str,
        base_url_override: str,
        spec: Mapping[str, Any] | None = None,
        url: str | None = None,
        description: str | None = None,
        include_operations: Sequence[str] | None = None,
        auth_connection_id: str | None = None,
        operation_edits: Sequence[OperationEditInput] | None = None,
        idempotency_key: str | None = None,
        wait_timeout: float | None = None,
        **options: Unpack[RequestOptions],
    ) -> Tool:
        """Import an OpenAPI document as one tool, with an operation for each endpoint. Needs tools:write.

        Send exactly one of ``spec`` (the document as a dict, sent as given) or ``url`` (a public
        https URL). ``base_url_override`` is the server the tool calls. ``include_operations`` picks
        operations by name (all when left out); ``operation_edits`` changes one operation's description,
        fixed values or auth. Check the import first with ``preview_openapi()``.

        Every call sends an Idempotency-Key, so a lost response is retried without making a second
        tool. ``idempotency_key`` and ``wait_timeout`` work as in ``create_webhook()``.
        """
        fields = {
            "name": name,
            "base_url_override": base_url_override,
            "spec": spec,
            "url": url,
            "description": description,
            "include_operations": include_operations,
            "auth_connection_id": auth_connection_id,
            "operation_edits": operation_edits,
        }
        request = _create_spec(
            ops.TOOLS_CREATE_OPENAPI, idempotency_key, wait_timeout, options, fields, _OPENAPI_KEEP_AS_IS
        )
        return self._client._request(request, model_parser(Tool))

    def preview_openapi(
        self,
        *,
        spec: Mapping[str, Any] | None = None,
        url: str | None = None,
        base_url_override: str | None = None,
        **options: Unpack[RequestOptions],
    ) -> OpenApiPreview:
        """List the operations ``create_openapi()`` would import from a document. Nothing is saved. Needs tools:write.

        Send exactly one of ``spec`` (the document as a dict, sent as given) or ``url``.
        """
        return self._client._request(_preview_spec(spec, url, base_url_override, options), model_parser(OpenApiPreview))


class Secrets(SyncResource):
    def list(
        self, *, offset: int | None = None, limit: int | None = None, **options: Unpack[RequestOptions]
    ) -> Page[Secret]:
        """The secrets in the workspace vault: ID, name and creation time. Needs tools:write.

        Values are never returned; they can only be entered in the portal. Use an ID as a tool's
        ``secret_id``. Iterating the page continues through the next pages.
        """
        parse = _page_parser(
            Secret, offset, limit, lambda next_offset: self.list(offset=next_offset, limit=limit, **options)
        )
        return self._client._request(_list_spec(ops.SECRETS_LIST, offset, limit, options), parse)


class AuthConnections(SyncResource):
    def list(
        self, *, offset: int | None = None, limit: int | None = None, **options: Unpack[RequestOptions]
    ) -> Page[AuthConnection]:
        """The auth connections in the workspace vault: ID, name, type and creation time. Needs tools:write.

        Credentials are never returned; they can only be entered in the portal. Use an ID as a tool's
        ``connection_id`` or ``auth_connection_id``. Iterating the page continues through the next pages.
        """
        parse = _page_parser(
            AuthConnection, offset, limit, lambda next_offset: self.list(offset=next_offset, limit=limit, **options)
        )
        return self._client._request(_list_spec(ops.AUTH_CONNECTIONS_LIST, offset, limit, options), parse)


# --- Async --------------------------------------------------------------------------------------


class AsyncTools(AsyncResource):
    def list(
        self, *, offset: int | None = None, limit: int | None = None, **options: Unpack[RequestOptions]
    ) -> AsyncPageRequest[Tool]:
        """The workspace's tools: ``await`` for one page, or ``async for`` over all. Needs tools:write.

        Tools show their URLs and the secret and connection IDs they use, never secret values.
        """
        parse = _async_page_parser(
            Tool, offset, limit, lambda next_offset: self.list(offset=next_offset, limit=limit, **options)
        )
        spec = _list_spec(ops.TOOLS_LIST, offset, limit, options)
        return AsyncPageRequest(lambda: self._client._request(spec, parse))

    async def get(self, tool_id: str, **options: Unpack[RequestOptions]) -> Tool:
        """Get one workspace tool. Needs tools:write."""
        return await self._client._request(_get_spec(tool_id, options), model_parser(Tool))

    async def create_webhook(
        self,
        *,
        name: str,
        webhook: WebhookInput,
        description: str | None = None,
        idempotency_key: str | None = None,
        wait_timeout: float | None = None,
        **options: Unpack[RequestOptions],
    ) -> Tool:
        """Create a tool that calls one public https URL with the parameters you describe. Needs tools:write.

        ``name`` must be unique in the workspace. Secret header values and auth connections are
        referenced by ID, from ``secrets.list()`` and ``auth_connections.list()``; plain values that
        look like credentials are refused. The API can't delete tools.

        Every call sends an Idempotency-Key, so a lost response is retried without making a second
        tool; pass your own ``idempotency_key`` to repeat a create yourself. ``wait_timeout`` works as
        in ``agents.create()``.
        """
        fields = {"name": name, "description": description, "webhook": webhook}
        spec = _create_spec(ops.TOOLS_CREATE_WEBHOOK, idempotency_key, wait_timeout, options, fields)
        return await self._client._request(spec, model_parser(Tool))

    async def create_openapi(
        self,
        *,
        name: str,
        base_url_override: str,
        spec: Mapping[str, Any] | None = None,
        url: str | None = None,
        description: str | None = None,
        include_operations: Sequence[str] | None = None,
        auth_connection_id: str | None = None,
        operation_edits: Sequence[OperationEditInput] | None = None,
        idempotency_key: str | None = None,
        wait_timeout: float | None = None,
        **options: Unpack[RequestOptions],
    ) -> Tool:
        """Import an OpenAPI document as one tool, with an operation for each endpoint. Needs tools:write.

        Send exactly one of ``spec`` (the document as a dict, sent as given) or ``url`` (a public
        https URL). ``base_url_override`` is the server the tool calls. ``include_operations`` picks
        operations by name (all when left out); ``operation_edits`` changes one operation's description,
        fixed values or auth. Check the import first with ``preview_openapi()``.

        Every call sends an Idempotency-Key, so a lost response is retried without making a second
        tool. ``idempotency_key`` and ``wait_timeout`` work as in ``create_webhook()``.
        """
        fields = {
            "name": name,
            "base_url_override": base_url_override,
            "spec": spec,
            "url": url,
            "description": description,
            "include_operations": include_operations,
            "auth_connection_id": auth_connection_id,
            "operation_edits": operation_edits,
        }
        request = _create_spec(
            ops.TOOLS_CREATE_OPENAPI, idempotency_key, wait_timeout, options, fields, _OPENAPI_KEEP_AS_IS
        )
        return await self._client._request(request, model_parser(Tool))

    async def preview_openapi(
        self,
        *,
        spec: Mapping[str, Any] | None = None,
        url: str | None = None,
        base_url_override: str | None = None,
        **options: Unpack[RequestOptions],
    ) -> OpenApiPreview:
        """List the operations ``create_openapi()`` would import from a document. Nothing is saved. Needs tools:write.

        Send exactly one of ``spec`` (the document as a dict, sent as given) or ``url``.
        """
        request = _preview_spec(spec, url, base_url_override, options)
        return await self._client._request(request, model_parser(OpenApiPreview))


class AsyncSecrets(AsyncResource):
    def list(
        self, *, offset: int | None = None, limit: int | None = None, **options: Unpack[RequestOptions]
    ) -> AsyncPageRequest[Secret]:
        """The secrets in the workspace vault: ID, name and creation time. Needs tools:write.

        Values are never returned; they can only be entered in the portal. Use an ID as a tool's
        ``secret_id``. ``await`` for one page, or ``async for`` over all.
        """
        parse = _async_page_parser(
            Secret, offset, limit, lambda next_offset: self.list(offset=next_offset, limit=limit, **options)
        )
        spec = _list_spec(ops.SECRETS_LIST, offset, limit, options)
        return AsyncPageRequest(lambda: self._client._request(spec, parse))


class AsyncAuthConnections(AsyncResource):
    def list(
        self, *, offset: int | None = None, limit: int | None = None, **options: Unpack[RequestOptions]
    ) -> AsyncPageRequest[AuthConnection]:
        """The auth connections in the workspace vault: ID, name, type and creation time. Needs tools:write.

        Credentials are never returned; they can only be entered in the portal. Use an ID as a tool's
        ``connection_id`` or ``auth_connection_id``. ``await`` for one page, or ``async for`` over all.
        """
        parse = _async_page_parser(
            AuthConnection, offset, limit, lambda next_offset: self.list(offset=next_offset, limit=limit, **options)
        )
        spec = _list_spec(ops.AUTH_CONNECTIONS_LIST, offset, limit, options)
        return AsyncPageRequest(lambda: self._client._request(spec, parse))


# --- Raw responses ------------------------------------------------------------------------------


class ToolsWithRawResponse:
    def __init__(self, tools: Tools) -> None:
        self.list = to_raw_response_wrapper(tools.list)
        self.get = to_raw_response_wrapper(tools.get)
        self.create_webhook = to_raw_response_wrapper(tools.create_webhook)
        self.create_openapi = to_raw_response_wrapper(tools.create_openapi)
        self.preview_openapi = to_raw_response_wrapper(tools.preview_openapi)


class SecretsWithRawResponse:
    def __init__(self, secrets: Secrets) -> None:
        self.list = to_raw_response_wrapper(secrets.list)


class AuthConnectionsWithRawResponse:
    def __init__(self, auth_connections: AuthConnections) -> None:
        self.list = to_raw_response_wrapper(auth_connections.list)


class AsyncToolsWithRawResponse:
    def __init__(self, tools: AsyncTools) -> None:
        self.list = async_to_raw_response_wrapper(tools.list)
        self.get = async_to_raw_response_wrapper(tools.get)
        self.create_webhook = async_to_raw_response_wrapper(tools.create_webhook)
        self.create_openapi = async_to_raw_response_wrapper(tools.create_openapi)
        self.preview_openapi = async_to_raw_response_wrapper(tools.preview_openapi)


class AsyncSecretsWithRawResponse:
    def __init__(self, secrets: AsyncSecrets) -> None:
        self.list = async_to_raw_response_wrapper(secrets.list)


class AsyncAuthConnectionsWithRawResponse:
    def __init__(self, auth_connections: AsyncAuthConnections) -> None:
        self.list = async_to_raw_response_wrapper(auth_connections.list)
