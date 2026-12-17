"""Request parameter types for agent management. Plain dicts with these keys type-check.

Keys are snake_case; the SDK sends them in the API's camelCase. Leave a key out to keep the
agent's current value. Values the API checks (lengths, ranges, enums) are not checked here.
"""

from __future__ import annotations

from collections.abc import Mapping, Sequence
from typing import Any, Literal, NotRequired

from typing_extensions import TypedDict

from .params import ClientToolParameter

__all__ = [
    "AgentAvatarInput",
    "AgentDbToolsInput",
    "AgentFillersInput",
    "AgentInterruptionInput",
    "AgentOpeningInput",
    "AgentRagInput",
    "AgentSettingsInput",
    "AgentVariableInput",
    "AgentVoiceInput",
    "CallLimitsInput",
    "ChatLimitsInput",
    "ClientToolParams",
    "CreateAgentParams",
    "CreateOpenApiToolParams",
    "CreateWebhookToolParams",
    "OpenApiSourceParams",
    "OperationEditAuthInput",
    "OperationEditInput",
    "OperationFieldValueInput",
    "PublishWorkflowParams",
    "RagParams",
    "ToolAssignmentInput",
    "UpdateAgentParams",
    "UpdateClientToolParams",
    "WebKnowledgeParams",
    "WebhookInput",
    "WebhookParamInput",
    "WebhookTargetInput",
    "WorkingHoursInput",
]


class AgentVoiceInput(TypedDict):
    """A voice the agent speaks with, from ``agent_voices.list()``, and the language it replies in with it.

    Mark at most one ``is_default``; with none marked, the first voice is the default. Tuning left
    out keeps a voice's current value; a new voice starts with the default tuning.
    """

    voice_id: str
    language: Literal["ar", "en"] | str
    is_default: NotRequired[bool]
    speed: NotRequired[float]
    cfg: NotRequired[float]
    num_steps: NotRequired[int]
    tashkeel: NotRequired[bool]
    expressiveness: NotRequired[int]


class AgentVariableInput(TypedDict):
    """A dynamic variable, used as ``{{ name }}`` in the instructions and the first message.

    ``kind``: ``input`` is set when a session starts, ``state`` may change during it, ``secret``
    is set from your server only and reaches tool headers only.
    """

    name: str
    kind: Literal["input", "state", "secret"] | str
    type: Literal["string", "number", "boolean", "enum"] | str
    enum_values: NotRequired[Sequence[str]]
    required: NotRequired[bool]
    default: NotRequired[str | int | float | bool]
    description: NotRequired[str]


class WorkingHoursInput(TypedDict):
    """When the agent answers, in minutes after local midnight. Send all three."""

    enabled: bool
    start_minute: int
    end_minute: int


class CallLimitsInput(TypedDict, total=False):
    """Limits on voice calls. ``None`` for ``concurrency_limit`` or ``daily_limit`` removes that cap."""

    max_duration_seconds: int
    idle_timeout_seconds: int
    concurrency_limit: int | None
    daily_limit: int | None


class ChatLimitsInput(TypedDict, total=False):
    """Limits on chats. ``None`` for ``concurrency_limit`` or ``daily_limit`` removes that cap."""

    max_duration_seconds: int
    max_messages: int
    concurrency_limit: int | None
    daily_limit: int | None


class AgentSettingsInput(TypedDict, total=False):
    """Recording, number reading, time zone, working hours and limits."""

    record_calls: bool
    normalize_numbers: bool
    time_zone: str
    working_hours: WorkingHoursInput
    limits: CallLimitsInput
    chat_limits: ChatLimitsInput


class AgentRagInput(TypedDict):
    """Answering from knowledge. ``top_k`` and ``min_similarity`` left out keep their value."""

    enabled: bool
    top_k: NotRequired[int]
    min_similarity: NotRequired[float]


class AgentDbToolsInput(TypedDict, total=False):
    """Looking things up in your databases. ``resource_ids`` is the whole list; empty means none.

    Linking databases also needs Manage tools for the key's creator.
    """

    enabled: bool
    top_k: int
    score_threshold: float
    resource_ids: Sequence[str]


class AgentFillersInput(TypedDict, total=False):
    """What the agent says while a lookup runs or a reply is slow. An empty list uses the default lines."""

    enabled: bool
    ack: Sequence[str]
    hold: Sequence[str]
    think: Sequence[str]
    think_sympathy: Sequence[str]


class AgentInterruptionInput(TypedDict, total=False):
    """How callers can cut in while the agent speaks."""

    mode: Literal["off", "smart", "fast"] | str
    min_words: int
    min_speech_seconds: float
    resume_after_seconds: float
    ignore_backchannels: bool
    extra_ignore_words: Sequence[str]


class AgentOpeningInput(TypedDict, total=False):
    """The first seconds of a call: who speaks first and how the opening plays."""

    first_speaker: Literal["agent", "caller"] | str
    speak_after_seconds: float
    instructions: str
    interruptible: bool


class AgentAvatarInput(TypedDict):
    """The face for avatar calls; it replaces the stored one."""

    provider: Literal["anam", "tavus", "liveavatar"] | str
    avatar_id: str
    avatar_model: NotRequired[str]
    video_quality: NotRequired[Literal["very_high", "high", "medium", "low"] | str]


class CreateAgentParams(TypedDict):
    """The keyword arguments of ``agents.create()``, as one dict: ``client.agents.create(**params)``."""

    name: str
    system_prompt: str
    voices: Sequence[AgentVoiceInput]
    llm_model: str
    description: NotRequired[str]
    first_message: NotRequired[str]
    variables: NotRequired[Sequence[AgentVariableInput]]


class UpdateAgentParams(TypedDict, total=False):
    """The keyword arguments of ``agents.update()``, as one dict: ``client.agents.update(agent, **params)``."""

    name: str
    description: str
    system_prompt: str
    first_message: str
    greeting_mode: Literal["text", "generated", "none"] | str
    variables: Sequence[AgentVariableInput]
    voices: Sequence[AgentVoiceInput]
    llm_model: str
    llm_temperature: float
    llm_reasoning_effort: Literal["", "none", "minimal", "low", "medium", "high", "xhigh"] | str
    settings: AgentSettingsInput
    rag: AgentRagInput
    db_tools: AgentDbToolsInput
    sound_tags: bool
    fillers: AgentFillersInput
    interruption: AgentInterruptionInput
    opening: AgentOpeningInput
    variables_on_missing: Literal["keep", "empty", "reject"] | str
    calls_offered: Literal["voice", "avatar", "both"] | str
    avatar: AgentAvatarInput


# --- Knowledge ----------------------------------------------------------------------------------


class WebKnowledgeParams(TypedDict):
    """The keyword arguments of ``agents.knowledge.add_web()``, as one dict.

    ``type``: ``single_url`` (the API's default) reads one page; ``website`` follows links from it,
    ``depth`` links deep and up to ``max_urls`` pages. ``name`` left out uses the URL.
    """

    url: str
    name: NotRequired[str]
    type: NotRequired[Literal["single_url", "website"] | str]
    depth: NotRequired[int]
    max_urls: NotRequired[int]


class RagParams(TypedDict):
    """The keyword arguments of ``agents.knowledge.set_rag()``, as one dict.

    ``top_k`` and ``min_similarity`` left out keep their value.
    """

    enabled: bool
    top_k: NotRequired[int]
    min_similarity: NotRequired[float]


# --- Tools --------------------------------------------------------------------------------------


class ToolAssignmentInput(TypedDict):
    """Save the response field ``path`` (such as ``order.status``) into the agent's state variable ``variable``."""

    path: str
    variable: str


class WebhookTargetInput(TypedDict):
    """Where a webhook tool calls: a public https ``url`` with ``{curly}`` path placeholders, and its ``method``."""

    url: str
    method: Literal["GET", "POST", "PUT", "PATCH", "DELETE"] | str
    timeout_ms: NotRequired[int]


class WebhookParamInput(TypedDict):
    """A value a webhook tool sends.

    ``value_type``: ``llm`` (the model fills it, guided by ``description``), ``constant`` (a fixed,
    non-secret ``constant_value``) or ``secret`` (a vault ``secret_id`` from ``secrets.list()``,
    header parameters only).
    """

    location: Literal["path", "query", "body", "header"] | str
    name: str
    data_type: Literal["string", "number", "boolean"] | str
    required: bool
    value_type: Literal["llm", "constant", "secret"] | str
    description: NotRequired[str]
    constant_value: NotRequired[str]
    secret_id: NotRequired[str]


class WebhookInput(TypedDict):
    """The call a webhook tool makes. ``connection_id`` is an auth connection from ``auth_connections.list()``."""

    target: WebhookTargetInput
    parameters: NotRequired[Sequence[WebhookParamInput]]
    connection_id: NotRequired[str]


class CreateWebhookToolParams(TypedDict):
    """The keyword arguments of ``tools.create_webhook()``, as one dict: ``client.tools.create_webhook(**params)``."""

    name: str
    webhook: WebhookInput
    description: NotRequired[str]


class OperationFieldValueInput(TypedDict):
    """A fixed value for a field the OpenAPI document declares.

    ``target`` is ``parameter`` (give its ``location``) or ``body``. ``value_type`` is ``constant``
    (with ``constant_value``) or ``secret`` (with ``secret_id``, header parameters only).
    """

    target: Literal["parameter", "body"] | str
    name: str
    value_type: Literal["constant", "secret"] | str
    location: NotRequired[Literal["path", "query", "header", "cookie"] | str]
    constant_value: NotRequired[str]
    secret_id: NotRequired[str]


class OperationEditAuthInput(TypedDict):
    """Which auth an operation uses: ``inherit`` the tool's, ``none``, or ``connection`` with ``connection_id``."""

    mode: Literal["inherit", "none", "connection"] | str
    connection_id: NotRequired[str]


class OperationEditInput(TypedDict):
    """Changes to one imported operation, by its ``name`` from ``tools.preview_openapi()``."""

    name: str
    description: NotRequired[str]
    field_values: NotRequired[Sequence[OperationFieldValueInput]]
    auth: NotRequired[OperationEditAuthInput]


class CreateOpenApiToolParams(TypedDict):
    """The keyword arguments of ``tools.create_openapi()``, as one dict. Send exactly one of ``spec`` or ``url``.

    ``spec`` is the OpenAPI document as a dict, sent as given.
    """

    name: str
    base_url_override: str
    spec: NotRequired[Mapping[str, Any]]
    url: NotRequired[str]
    description: NotRequired[str]
    include_operations: NotRequired[Sequence[str]]
    auth_connection_id: NotRequired[str]
    operation_edits: NotRequired[Sequence[OperationEditInput]]


class OpenApiSourceParams(TypedDict, total=False):
    """The keyword arguments of ``tools.preview_openapi()``. Send exactly one of ``spec`` or ``url``."""

    spec: Mapping[str, Any]
    url: str
    base_url_override: str


# --- Workflow -----------------------------------------------------------------------------------


class PublishWorkflowParams(TypedDict):
    """The keyword arguments of ``agents.workflow.publish()``, as one dict.

    ``revision`` is the draft revision you checked: if the draft changed since, nothing is published.
    """

    revision: int


# --- Client tools -------------------------------------------------------------------------------


class ClientToolParams(TypedDict):
    """The keyword arguments of ``agents.client_tools.create()``, as one dict.

    ``parameters`` take the same shape as a session's client tool arguments (``ClientToolParameter``).
    ``timeout_seconds`` is how long the agent waits for the app's answer (1 to 60, 10 by default).
    """

    name: str
    description: str
    parameters: Sequence[ClientToolParameter]
    expects_response: NotRequired[bool]
    timeout_seconds: NotRequired[float]
    assignments: NotRequired[Sequence[ToolAssignmentInput]]


class UpdateClientToolParams(TypedDict, total=False):
    """The keyword arguments of ``agents.client_tools.update()`` after the tool's name, as one dict.

    ``new_name`` renames the tool (the API's ``name`` field). Left out, a field keeps its value.
    """

    new_name: str
    description: str
    parameters: Sequence[ClientToolParameter]
    expects_response: bool
    timeout_seconds: float
    assignments: Sequence[ToolAssignmentInput]
