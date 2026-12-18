"""Response models for agent management.

Attribute names are snake_case versions of the API's fields; ``.raw`` keeps the JSON as received.
Enum values (``status``, ``greeting_mode``, ``kind``, ...) are open: expect values added later.
"""

from __future__ import annotations

import json
from collections.abc import Callable
from dataclasses import dataclass
from datetime import datetime
from typing import Any

from ._base import (
    M,
    Model,
    api_field,
    to_bool,
    to_datetime,
    to_float,
    to_int,
    to_model,
    to_models,
    to_str,
    to_values,
)

__all__ = [
    "Agent",
    "AgentAvatar",
    "AgentComparison",
    "AgentDbTools",
    "AgentFillers",
    "AgentInterruption",
    "AgentLlm",
    "AgentOpening",
    "AgentOverview",
    "AgentRag",
    "AgentSettings",
    "AgentSummary",
    "AgentToolList",
    "AgentVariable",
    "AgentVoice",
    "AgentVoiceRef",
    "AgentVoiceSettings",
    "AgentWidgetSettings",
    "AgentWorkflowSummary",
    "AttachedTool",
    "AuthConnection",
    "CallLimits",
    "ChatLimits",
    "ClientToolCall",
    "ClientToolDefinition",
    "ClientToolDefinitionParameter",
    "Conversation",
    "ConversationDetail",
    "ConversationTag",
    "ConversationWorkflow",
    "GreetingPreset",
    "KnowledgeItem",
    "LlmEstimate",
    "LlmModel",
    "Message",
    "MessageAudio",
    "OpenApiPreview",
    "OpenApiPreviewBodyField",
    "OpenApiPreviewOperation",
    "OpenApiPreviewParameter",
    "RagSettings",
    "RecordingLink",
    "Secret",
    "SystemTool",
    "TestRun",
    "TestRunDetail",
    "TokenPrices",
    "Tool",
    "ToolAssignment",
    "ToolIntegration",
    "ToolOpenApi",
    "ToolWebhook",
    "ToolWebhookParam",
    "UserRef",
    "VariableUsage",
    "VariableWarning",
    "VoiceDisplayName",
    "WidgetLook",
    "Workflow",
    "WorkflowFinding",
    "WorkflowNeedsAttention",
    "WorkflowPublishResult",
    "WorkflowRemoved",
    "WorkingHours",
]


def to_strs(value: Any) -> tuple[str, ...] | None:
    """A list of strings; other items are skipped."""
    if not isinstance(value, list):
        return None
    return tuple(item for item in value if isinstance(item, str))


def to_scalar(value: Any) -> str | int | float | bool | None:
    """A plain value: a string, number or boolean."""
    return value if isinstance(value, (str, int, float, bool)) else None


def to_json_object(value: Any) -> dict[str, Any]:
    """A JSON object sent as JSON text, parsed. Text that isn't a JSON object gives ``{}``: ``.raw`` keeps it."""
    if isinstance(value, dict):
        return dict(value)
    if isinstance(value, str):
        try:
            parsed = json.loads(value)
        except (ValueError, RecursionError):
            return {}
        return parsed if isinstance(parsed, dict) else {}
    return {}


def to_model_map(model: type[M]) -> Callable[[Any], dict[str, M] | None]:
    """A JSON object whose values are all ``model``, keyed by data such as an agent ID."""

    def convert(value: Any) -> dict[str, M] | None:
        if not isinstance(value, dict):
            return None
        return {key: model._from_json(item) for key, item in value.items() if isinstance(item, dict)}

    return convert


# --- Parts of an agent --------------------------------------------------------------------------


@dataclass(frozen=True, slots=True, kw_only=True)
class AgentVoiceRef(Model):
    """The agent's default voice. ``name`` is None when the voice is gone."""

    id: str | None = api_field("id", to_str)
    name: str | None = api_field("name", to_str)


@dataclass(frozen=True, slots=True, kw_only=True)
class AgentLlm(Model):
    """The language model the agent thinks with. ``reasoning_effort`` is None for the model's default."""

    provider: str | None = api_field("provider", to_str)
    model: str | None = api_field("model", to_str)
    temperature: float | None = api_field("temperature", to_float)
    reasoning_effort: str | None = api_field("reasoningEffort", to_str)


@dataclass(frozen=True, slots=True, kw_only=True)
class AgentOpening(Model):
    """The first seconds of a call. ``first_speaker`` is ``agent`` or ``caller``."""

    first_speaker: str | None = api_field("firstSpeaker", to_str)
    speak_after_seconds: float | None = api_field("speakAfterSeconds", to_float)
    instructions: str | None = api_field("instructions", to_str)
    interruptible: bool | None = api_field("interruptible", to_bool)


@dataclass(frozen=True, slots=True, kw_only=True)
class GreetingPreset(Model):
    """A saved opening line, per language in ``texts``."""

    key: str | None = api_field("key", to_str)
    texts: dict[str, Any] | None = api_field("texts", to_values)
    is_default: bool | None = api_field("isDefault", to_bool)


@dataclass(frozen=True, slots=True, kw_only=True)
class AgentVariable(Model):
    """A dynamic variable. ``kind`` is ``input``, ``state`` or ``secret``; a secret never has a ``default``."""

    name: str | None = api_field("name", to_str)
    kind: str | None = api_field("kind", to_str)
    type: str | None = api_field("type", to_str)
    enum_values: tuple[str, ...] | None = api_field("enumValues", to_strs)
    required: bool | None = api_field("required", to_bool)
    default: str | int | float | bool | None = api_field("default", to_scalar)
    description: str | None = api_field("description", to_str)


@dataclass(frozen=True, slots=True, kw_only=True)
class VariableWarning(Model):
    """Something worth a look, never an error, such as a ``{{ name }}`` that isn't declared."""

    code: str | None = api_field("code", to_str)
    variable: str | None = api_field("variable", to_str)
    where: str | None = api_field("where", to_str)


@dataclass(frozen=True, slots=True, kw_only=True)
class AgentVoiceSettings(Model):
    """A voice the agent speaks with, and its tuning."""

    voice_id: str | None = api_field("voiceId", to_str)
    language: str | None = api_field("language", to_str)
    is_default: bool | None = api_field("isDefault", to_bool)
    speed: float | None = api_field("speed", to_float)
    cfg: float | None = api_field("cfg", to_float)
    num_steps: int | None = api_field("numSteps", to_int)
    tashkeel: bool | None = api_field("tashkeel", to_bool)
    expressiveness: int | None = api_field("expressiveness", to_int)


@dataclass(frozen=True, slots=True, kw_only=True)
class WorkingHours(Model):
    """When the agent answers, in minutes after local midnight."""

    enabled: bool | None = api_field("enabled", to_bool)
    start_minute: int | None = api_field("startMinute", to_int)
    end_minute: int | None = api_field("endMinute", to_int)


@dataclass(frozen=True, slots=True, kw_only=True)
class CallLimits(Model):
    """Limits on voice calls. A None limit is no cap."""

    max_duration_seconds: int | None = api_field("maxDurationSeconds", to_int)
    idle_timeout_seconds: int | None = api_field("idleTimeoutSeconds", to_int)
    concurrency_limit: int | None = api_field("concurrencyLimit", to_int)
    daily_limit: int | None = api_field("dailyLimit", to_int)


@dataclass(frozen=True, slots=True, kw_only=True)
class ChatLimits(Model):
    """Limits on chats. A None limit is no cap."""

    max_duration_seconds: int | None = api_field("maxDurationSeconds", to_int)
    max_messages: int | None = api_field("maxMessages", to_int)
    concurrency_limit: int | None = api_field("concurrencyLimit", to_int)
    daily_limit: int | None = api_field("dailyLimit", to_int)


@dataclass(frozen=True, slots=True, kw_only=True)
class AgentSettings(Model):
    """Call settings: recording, number reading, working hours and limits."""

    record_calls: bool | None = api_field("recordCalls", to_bool)
    normalize_numbers: bool | None = api_field("normalizeNumbers", to_bool)
    time_zone: str | None = api_field("timeZone", to_str)
    working_hours: WorkingHours | None = api_field("workingHours", to_model(WorkingHours))
    limits: CallLimits | None = api_field("limits", to_model(CallLimits))
    chat_limits: ChatLimits | None = api_field("chatLimits", to_model(ChatLimits))


@dataclass(frozen=True, slots=True, kw_only=True)
class AgentRag(Model):
    """How the agent answers from its knowledge."""

    enabled: bool | None = api_field("enabled", to_bool)
    top_k: int | None = api_field("topK", to_int)
    min_similarity: float | None = api_field("minSimilarity", to_float)


@dataclass(frozen=True, slots=True, kw_only=True)
class AgentDbTools(Model):
    """How the agent looks things up in your databases. ``resource_ids`` empty means none."""

    enabled: bool | None = api_field("enabled", to_bool)
    top_k: int | None = api_field("topK", to_int)
    score_threshold: float | None = api_field("scoreThreshold", to_float)
    resource_ids: tuple[str, ...] | None = api_field("resourceIds", to_strs)


@dataclass(frozen=True, slots=True, kw_only=True)
class AgentFillers(Model):
    """What the agent says while a lookup runs or a reply is slow. An empty list uses the default lines."""

    enabled: bool | None = api_field("enabled", to_bool)
    ack: tuple[str, ...] | None = api_field("ack", to_strs)
    hold: tuple[str, ...] | None = api_field("hold", to_strs)
    think: tuple[str, ...] | None = api_field("think", to_strs)
    think_sympathy: tuple[str, ...] | None = api_field("thinkSympathy", to_strs)


@dataclass(frozen=True, slots=True, kw_only=True)
class AgentInterruption(Model):
    """How callers can cut in while the agent speaks. ``mode`` is ``off``, ``smart`` or ``fast``."""

    mode: str | None = api_field("mode", to_str)
    min_words: int | None = api_field("minWords", to_int)
    min_speech_seconds: float | None = api_field("minSpeechSeconds", to_float)
    resume_after_seconds: float | None = api_field("resumeAfterSeconds", to_float)
    ignore_backchannels: bool | None = api_field("ignoreBackchannels", to_bool)
    extra_ignore_words: tuple[str, ...] | None = api_field("extraIgnoreWords", to_strs)


@dataclass(frozen=True, slots=True, kw_only=True)
class AgentAvatar(Model):
    """The face for avatar calls. ``avatar_model`` and ``video_quality`` are None for the provider's default."""

    provider: str | None = api_field("provider", to_str)
    avatar_id: str | None = api_field("avatarId", to_str)
    avatar_model: str | None = api_field("avatarModel", to_str)
    video_quality: str | None = api_field("videoQuality", to_str)


@dataclass(frozen=True, slots=True, kw_only=True)
class AgentWorkflowSummary(Model):
    """The workflow state. ``agents.workflow.get()`` has the document."""

    published: bool | None = api_field("published", to_bool)
    needs_attention: bool | None = api_field("needsAttention", to_bool)


@dataclass(frozen=True, slots=True, kw_only=True)
class UserRef(Model):
    """A workspace member. A change made with an API key names the member who created the key."""

    id: str | None = api_field("id", to_str)
    name: str | None = api_field("name", to_str)


# --- Agents -------------------------------------------------------------------------------------


@dataclass(frozen=True, slots=True, kw_only=True)
class AgentSummary(Model):
    """An agent in ``agents.list()``. ``get()`` returns the full ``Agent``.

    ``status`` is ``active`` or ``archived``. ``voice`` and ``dialect`` are the default voice's, or None.
    """

    id: str = api_field("id", to_str, required=True)
    name: str | None = api_field("name", to_str)
    description: str | None = api_field("description", to_str)
    status: str | None = api_field("status", to_str)
    voice: AgentVoiceRef | None = api_field("voice", to_model(AgentVoiceRef))
    dialect: str | None = api_field("dialect", to_str)
    llm: AgentLlm | None = api_field("llm", to_model(AgentLlm))
    channels_count: int | None = api_field("channelsCount", to_int)
    sessions_count: int | None = api_field("sessionsCount", to_int)
    updated_at: datetime | None = api_field("updatedAt", to_datetime)


@dataclass(frozen=True, slots=True, kw_only=True)
class Agent(AgentSummary):
    """An agent with all its settings.

    ``first_message`` is None when the agent writes its own opening line. ``greeting_mode`` is
    ``text``, ``generated`` or ``none``. ``workflow`` and ``avatar`` are None when there is none.
    """

    first_message: str | None = api_field("firstMessage", to_str)
    greeting_mode: str | None = api_field("greetingMode", to_str)
    opening: AgentOpening | None = api_field("opening", to_model(AgentOpening))
    greeting_presets: tuple[GreetingPreset, ...] | None = api_field("greetingPresets", to_models(GreetingPreset))
    system_prompt: str | None = api_field("systemPrompt", to_str)
    variables: tuple[AgentVariable, ...] | None = api_field("variables", to_models(AgentVariable))
    variables_on_missing: str | None = api_field("variablesOnMissing", to_str)
    variable_warnings: tuple[VariableWarning, ...] | None = api_field("variableWarnings", to_models(VariableWarning))
    voices: tuple[AgentVoiceSettings, ...] | None = api_field("voices", to_models(AgentVoiceSettings))
    settings: AgentSettings | None = api_field("settings", to_model(AgentSettings))
    rag: AgentRag | None = api_field("rag", to_model(AgentRag))
    db_tools: AgentDbTools | None = api_field("dbTools", to_model(AgentDbTools))
    sound_tags: bool | None = api_field("soundTags", to_bool)
    fillers: AgentFillers | None = api_field("fillers", to_model(AgentFillers))
    interruption: AgentInterruption | None = api_field("interruption", to_model(AgentInterruption))
    calls_offered: str | None = api_field("callsOffered", to_str)
    avatar: AgentAvatar | None = api_field("avatar", to_model(AgentAvatar))
    workflow: AgentWorkflowSummary | None = api_field("workflow", to_model(AgentWorkflowSummary))
    knowledge_count: int | None = api_field("knowledgeCount", to_int)
    tools_count: int | None = api_field("toolsCount", to_int)
    created_by: UserRef | None = api_field("createdBy", to_model(UserRef))
    last_modified_by: UserRef | None = api_field("lastModifiedBy", to_model(UserRef))
    created_at: datetime | None = api_field("createdAt", to_datetime)


@dataclass(frozen=True, slots=True, kw_only=True)
class AgentOverview(Model):
    """An agent's numbers for the last 30 days. ``resolved_pct`` (0 to 100) is None with no conversations."""

    voice_calls: int | None = api_field("voiceCalls", to_int)
    text_conversations: int | None = api_field("textConversations", to_int)
    unique_customers: int | None = api_field("uniqueCustomers", to_int)
    resolved_pct: float | None = api_field("resolvedPct", to_float)
    avg_call_duration_seconds: float | None = api_field("avgCallDurationSeconds", to_float)
    credits_used_this_month: int | None = api_field("creditsUsedThisMonth", to_int)
    reply_p50_ms: float | None = api_field("replyP50Ms", to_float)
    reply_p95_ms: float | None = api_field("replyP95Ms", to_float)


@dataclass(frozen=True, slots=True, kw_only=True)
class AgentComparison(Model):
    """The result of ``agents.compare()``: the agents in the order you sent, and ``overview`` keyed by agent ID.

    The API keys ``overview`` by the agent ID in lower case.
    """

    agents: tuple[Agent, ...] | None = api_field("agents", to_models(Agent))
    overview: dict[str, AgentOverview] | None = api_field("overview", to_model_map(AgentOverview))


# --- Conversations and test runs ----------------------------------------------------------------


@dataclass(frozen=True, slots=True, kw_only=True)
class ConversationTag(Model):
    """A tag a conversation carries."""

    id: str | None = api_field("id", to_str)
    name: str | None = api_field("name", to_str)


@dataclass(frozen=True, slots=True, kw_only=True)
class ConversationWorkflow(Model):
    """The workflow a conversation ran. ``draft`` is True for the unpublished draft.

    ``summary`` (the path it took) is None until the call ends.
    """

    version: int | None = api_field("version", to_int)
    draft: bool | None = api_field("draft", to_bool)
    summary: dict[str, Any] | None = api_field("summary", to_values)


@dataclass(frozen=True, slots=True, kw_only=True)
class Conversation(Model):
    """A conversation in ``agents.conversations.list()``. ``get()`` returns the full ``ConversationDetail``.

    ``status`` is ``open``, ``resolved`` or ``failed``. ``channel`` is where it happened, such as ``web_chat``
    or ``sip_trunk``. ``duration_ms`` is None while it is open. Enum values are open: expect new ones.
    """

    id: str = api_field("id", to_str, required=True)
    channel: str | None = api_field("channel", to_str)
    status: str | None = api_field("status", to_str)
    started_at: datetime | None = api_field("startedAt", to_datetime)
    duration_ms: float | None = api_field("durationMs", to_float)
    rating: float | None = api_field("rating", to_float)
    summary: str | None = api_field("summary", to_str)


@dataclass(frozen=True, slots=True, kw_only=True)
class ConversationDetail(Conversation):
    """A conversation with its numbers, variables and tags.

    ``start_variables`` and ``final_variables`` never show ``secret__`` values. ``end_reason`` is open
    (``end_call``, ``user_left``, ``idle_timeout``, ...) and None while the conversation is open.
    ``credits`` and ``llm_credits`` are None when not measured.
    """

    start_variables: dict[str, Any] | None = api_field("startVariables", to_values)
    final_variables: dict[str, Any] | None = api_field("finalVariables", to_values)
    close_reason: str | None = api_field("closeReason", to_str)
    turns: int | None = api_field("turns", to_int)
    tools_used: tuple[str, ...] | None = api_field("toolsUsed", to_strs)
    credits: float | None = api_field("credits", to_float)
    ended_at: datetime | None = api_field("endedAt", to_datetime)
    end_reason: str | None = api_field("endReason", to_str)
    message_count: int | None = api_field("messageCount", to_int)
    avg_response_ms: float | None = api_field("avgResponseMs", to_float)
    tool_calls: int | None = api_field("toolCalls", to_int)
    llm_credits: float | None = api_field("llmCredits", to_float)
    language: str | None = api_field("language", to_str)
    dialect: str | None = api_field("dialect", to_str)
    tags: tuple[ConversationTag, ...] | None = api_field("tags", to_models(ConversationTag))
    workflow: ConversationWorkflow | None = api_field("workflow", to_model(ConversationWorkflow))
    rating_comment: str | None = api_field("ratingComment", to_str)
    widget_origin: str | None = api_field("widgetOrigin", to_str)
    customer_name: str | None = api_field("customerName", to_str)
    contact_id: str | None = api_field("contactId", to_str)


@dataclass(frozen=True, slots=True, kw_only=True)
class MessageAudio(Model):
    """Where a message sits in the call recording, in milliseconds."""

    start_ms: float | None = api_field("startMs", to_float)
    end_ms: float | None = api_field("endMs", to_float)


@dataclass(frozen=True, slots=True, kw_only=True)
class ClientToolCall(Model):
    """A client tool the agent called on a turn.

    ``outcome`` is open: ``ok``, ``sent``, ``timeout``, ``unavailable``, ``error``.
    ``arguments`` and ``result`` are text, cut to 1 KiB.
    """

    name: str | None = api_field("name", to_str)
    outcome: str | None = api_field("outcome", to_str)
    duration_ms: float | None = api_field("durationMs", to_float)
    arguments: str | None = api_field("arguments", to_str)
    result: str | None = api_field("result", to_str)


@dataclass(frozen=True, slots=True, kw_only=True)
class Message(Model):
    """One message of a conversation or test run.

    ``direction`` is ``inbound`` (customer) or ``outbound`` (agent); ``sender`` is ``customer`` or ``bot``.
    ``type`` is open (``text``, ``card``, ...). ``audio`` is None without a recording; ``workflow`` is None
    when the agent ran without one; ``variables`` never show ``secret__`` values.
    """

    id: str = api_field("id", to_str, required=True)
    direction: str | None = api_field("direction", to_str)
    sender: str | None = api_field("sender", to_str)
    text: str | None = api_field("text", to_str)
    created_at: datetime | None = api_field("createdAt", to_datetime)
    type: str | None = api_field("type", to_str)
    status: str | None = api_field("status", to_str)
    latency_ms: float | None = api_field("latencyMs", to_float)
    brain_ms: float | None = api_field("brainMs", to_float)
    credits: float | None = api_field("credits", to_float)
    llm_credits: float | None = api_field("llmCredits", to_float)
    tag: str | None = api_field("tag", to_str)
    audio: MessageAudio | None = api_field("audio", to_model(MessageAudio))
    workflow: dict[str, Any] | None = api_field("workflow", to_values)
    variables: dict[str, Any] | None = api_field("variables", to_values)
    client_tools: tuple[ClientToolCall, ...] | None = api_field("clientTools", to_models(ClientToolCall))


@dataclass(frozen=True, slots=True, kw_only=True)
class RecordingLink(Model):
    """A signed link to a call recording. It stops working at ``expires_at``, 15 minutes after you asked.

    ``url`` is a credential: it is left out of ``repr()``, so don't log or store it.
    """

    url: str = api_field("url", to_str, required=True, secret=True)
    expires_at: datetime | None = api_field("expiresAt", to_datetime)
    format: str | None = api_field("format", to_str)
    duration_ms: float | None = api_field("durationMs", to_float)


@dataclass(frozen=True, slots=True, kw_only=True)
class TestRun(Model):
    """A test run of an agent. ``kind`` is ``chat`` or ``voice``; ``status`` is ``running``, ``passed``,
    ``failed`` or ``incomplete`` (open: expect new ones).

    ``ended_at``, the reply times and ``planned_turns`` are None until they apply.
    """

    __test__ = False  # not a pytest test class

    id: str = api_field("id", to_str, required=True)
    kind: str | None = api_field("kind", to_str)
    status: str | None = api_field("status", to_str)
    started_at: datetime | None = api_field("startedAt", to_datetime)
    ended_at: datetime | None = api_field("endedAt", to_datetime)
    latency_ms: float | None = api_field("latencyMs", to_float)
    reply_p50_ms: float | None = api_field("replyP50Ms", to_float)
    reply_p95_ms: float | None = api_field("replyP95Ms", to_float)
    turns: int | None = api_field("turns", to_int)
    tools_triggered: int | None = api_field("toolsTriggered", to_int)
    tools_total: int | None = api_field("toolsTotal", to_int)
    planned_turns: int | None = api_field("plannedTurns", to_int)


@dataclass(frozen=True, slots=True, kw_only=True)
class TestRunDetail(TestRun):
    """A test run with its ``messages``, oldest first."""

    __test__ = False

    messages: tuple[Message, ...] | None = api_field("messages", to_models(Message))


# --- Knowledge ----------------------------------------------------------------------------------


@dataclass(frozen=True, slots=True, kw_only=True)
class KnowledgeItem(Model):
    """A knowledge folder or source the agent answers from.

    ``kind`` is ``folder``, ``file`` or ``web``; a web source's ``name`` shows its host and path only.
    ``status`` is the source's indexing status (``pending``, ``crawling``, ``processing``, ``ready``,
    ``failed``, ...; open: expect new ones), and None for a folder.
    """

    id: str = api_field("id", to_str, required=True)
    name: str | None = api_field("name", to_str)
    kind: str | None = api_field("kind", to_str)
    status: str | None = api_field("status", to_str)


@dataclass(frozen=True, slots=True, kw_only=True)
class RagSettings(AgentRag):
    """How the agent answers from its knowledge, as ``agents.knowledge.set_rag()`` saved it."""


# --- Tools on an agent --------------------------------------------------------------------------


@dataclass(frozen=True, slots=True, kw_only=True)
class SystemTool(Model):
    """A built-in tool and whether the agent can use it.

    ``key`` is open: ``web_search``, ``dialect_detection``, ``end_conversation``, ``transfer_to_human``, ...
    """

    key: str | None = api_field("key", to_str)
    name: str | None = api_field("name", to_str)
    enabled: bool | None = api_field("enabled", to_bool)


@dataclass(frozen=True, slots=True, kw_only=True)
class ToolAssignment(Model):
    """A response field (``path``, such as ``order.status``) saved into the state variable ``variable``."""

    path: str | None = api_field("path", to_str)
    variable: str | None = api_field("variable", to_str)


@dataclass(frozen=True, slots=True, kw_only=True)
class AttachedTool(Model):
    """A workspace tool attached to the agent. Its URL and credentials are never shown here.

    ``type`` is ``webhook``, ``openapi`` or ``integration``. ``assignments`` are the response fields
    this agent saves into its state variables after the tool's successful call.
    """

    id: str = api_field("id", to_str, required=True)
    name: str | None = api_field("name", to_str)
    type: str | None = api_field("type", to_str)
    description: str | None = api_field("description", to_str)
    assignments: tuple[ToolAssignment, ...] | None = api_field("assignments", to_models(ToolAssignment))


@dataclass(frozen=True, slots=True, kw_only=True)
class AgentToolList(Model):
    """The agent's tools: the built-in ones (``system``) and the workspace tools attached to it (``attached``)."""

    system: tuple[SystemTool, ...] | None = api_field("system", to_models(SystemTool))
    attached: tuple[AttachedTool, ...] | None = api_field("attached", to_models(AttachedTool))


# --- Workspace tools, secrets and auth connections ----------------------------------------------


@dataclass(frozen=True, slots=True, kw_only=True)
class ToolWebhookParam(Model):
    """A value a webhook tool sends. ``value_type`` is ``llm``, ``constant`` or ``secret``.

    Constant values are never returned. ``secret_id`` is set when ``value_type`` is ``secret``.
    """

    location: str | None = api_field("location", to_str)
    name: str | None = api_field("name", to_str)
    data_type: str | None = api_field("dataType", to_str)
    required: bool | None = api_field("required", to_bool)
    description: str | None = api_field("description", to_str)
    value_type: str | None = api_field("valueType", to_str)
    secret_id: str | None = api_field("secretId", to_str)


@dataclass(frozen=True, slots=True, kw_only=True, repr=False)  # Model.__repr__ redacts the link
class ToolWebhook(Model):
    """The call a webhook tool makes. ``timeout_ms`` is None for the default; ``connection_id`` None for no auth."""

    url: str | None = api_field("url", to_str, link=True)
    method: str | None = api_field("method", to_str)
    timeout_ms: int | None = api_field("timeoutMs", to_int)
    connection_id: str | None = api_field("connectionId", to_str)
    parameters: tuple[ToolWebhookParam, ...] | None = api_field("parameters", to_models(ToolWebhookParam))


@dataclass(frozen=True, slots=True, kw_only=True, repr=False)  # Model.__repr__ redacts the link
class ToolOpenApi(Model):
    """An OpenAPI tool's import. ``status`` is ``importing``, ``ready`` or ``failed``; ``error`` says why it failed.

    ``include_operations`` empty means every operation.
    """

    api_title: str | None = api_field("apiTitle", to_str)
    operation_count: int | None = api_field("operationCount", to_int)
    status: str | None = api_field("status", to_str)
    base_url: str | None = api_field("baseUrl", to_str, link=True)
    include_operations: tuple[str, ...] | None = api_field("includeOperations", to_strs)
    auth_connection_id: str | None = api_field("authConnectionId", to_str)
    error: str | None = api_field("error", to_str)


@dataclass(frozen=True, slots=True, kw_only=True)
class ToolIntegration(Model):
    """An integration tool, such as ``provider`` ``slack`` with ``key`` ``add_reaction``."""

    provider: str | None = api_field("provider", to_str)
    key: str | None = api_field("key", to_str)


@dataclass(frozen=True, slots=True, kw_only=True)
class Tool(Model):
    """A workspace tool. ``type`` is ``webhook``, ``openapi`` or ``integration`` (open: expect new ones).

    Only the part for its type is set: ``webhook``, ``openapi`` or ``integration``; the others are None.
    """

    id: str = api_field("id", to_str, required=True)
    name: str | None = api_field("name", to_str)
    type: str | None = api_field("type", to_str)
    description: str | None = api_field("description", to_str)
    created_at: datetime | None = api_field("createdAt", to_datetime)
    updated_at: datetime | None = api_field("updatedAt", to_datetime)
    webhook: ToolWebhook | None = api_field("webhook", to_model(ToolWebhook))
    openapi: ToolOpenApi | None = api_field("openapi", to_model(ToolOpenApi))
    integration: ToolIntegration | None = api_field("integration", to_model(ToolIntegration))


@dataclass(frozen=True, slots=True, kw_only=True)
class OpenApiPreviewParameter(Model):
    """A parameter of a previewed operation. ``location`` is ``path``, ``query``, ``header`` or ``cookie``."""

    name: str | None = api_field("name", to_str)
    location: str | None = api_field("location", to_str)
    required: bool | None = api_field("required", to_bool)
    type: str | None = api_field("type", to_str)


@dataclass(frozen=True, slots=True, kw_only=True)
class OpenApiPreviewBodyField(Model):
    """A top-level request body field of a previewed operation."""

    name: str | None = api_field("name", to_str)
    type: str | None = api_field("type", to_str)
    required: bool | None = api_field("required", to_bool)


@dataclass(frozen=True, slots=True, kw_only=True)
class OpenApiPreviewOperation(Model):
    """An operation a tool would import. ``name`` is the one ``operation_edits`` uses."""

    name: str | None = api_field("name", to_str)
    method: str | None = api_field("method", to_str)
    path: str | None = api_field("path", to_str)
    description: str | None = api_field("description", to_str)
    mutating: bool | None = api_field("mutating", to_bool)
    parameters: tuple[OpenApiPreviewParameter, ...] | None = api_field("parameters", to_models(OpenApiPreviewParameter))
    body_fields: tuple[OpenApiPreviewBodyField, ...] | None = api_field(
        "bodyFields", to_models(OpenApiPreviewBodyField)
    )


@dataclass(frozen=True, slots=True, kw_only=True, repr=False)  # Model.__repr__ redacts the link
class OpenApiPreview(Model):
    """What ``tools.create_openapi()`` would import from a document. Nothing is saved.

    ``warnings`` are things the import would skip or change. ``base_url`` is the server the document
    declares, or an empty string.
    """

    api_title: str | None = api_field("apiTitle", to_str)
    operation_count: int | None = api_field("operationCount", to_int)
    warnings: tuple[str, ...] | None = api_field("warnings", to_strs)
    base_url: str | None = api_field("baseUrl", to_str, link=True)
    operations: tuple[OpenApiPreviewOperation, ...] | None = api_field("operations", to_models(OpenApiPreviewOperation))


@dataclass(frozen=True, slots=True, kw_only=True)
class Secret(Model):
    """A secret in the workspace vault: its ID (for a ``secret_id``) and name. The value is never returned."""

    id: str = api_field("id", to_str, required=True)
    name: str | None = api_field("name", to_str)
    created_at: datetime | None = api_field("createdAt", to_datetime)


@dataclass(frozen=True, slots=True, kw_only=True)
class AuthConnection(Model):
    """An auth connection in the workspace vault, for a ``connection_id`` or ``auth_connection_id``.

    ``type`` is open, such as ``bearer``. Credentials are never returned.
    """

    id: str = api_field("id", to_str, required=True)
    name: str | None = api_field("name", to_str)
    type: str | None = api_field("type", to_str)
    created_at: datetime | None = api_field("createdAt", to_datetime)


# --- Workflow -----------------------------------------------------------------------------------


@dataclass(frozen=True, slots=True, kw_only=True)
class WorkflowNeedsAttention(Model):
    """The published workflow uses something that is gone. ``reason`` is open, such as ``tool_removed``."""

    reason: str | None = api_field("reason", to_str)
    at: datetime | None = api_field("at", to_datetime)


@dataclass(frozen=True, slots=True, kw_only=True)
class Workflow(Model):
    """An agent's workflow: the draft document with its revision, and the published version.

    ``document`` is the draft (``workflow.nodes``, ``workflow.edges`` and ``dynamic_variables``) as a
    dict, parsed from the JSON text the API sends; ``.raw["document"]`` keeps that text. It is None
    when the agent has no workflow, and ``{}`` when the stored text isn't a JSON object. Pass
    ``revision`` back to ``save_draft()`` and ``publish()``; it is 0 when there is no draft.
    ``published_version`` is None when nothing is published. ``needs_attention`` is set when the
    published workflow uses something that is gone.
    """

    document: dict[str, Any] | None = api_field("document", to_json_object)
    revision: int | None = api_field("revision", to_int)
    updated_at: datetime | None = api_field("updatedAt", to_datetime)
    published_version: int | None = api_field("publishedVersion", to_int)
    published_at: datetime | None = api_field("publishedAt", to_datetime)
    has_unpublished_changes: bool | None = api_field("hasUnpublishedChanges", to_bool)
    needs_attention: WorkflowNeedsAttention | None = api_field("needsAttention", to_model(WorkflowNeedsAttention))


@dataclass(frozen=True, slots=True, kw_only=True)
class WorkflowFinding(Model):
    """A check that found something at publish. ``level`` ``error`` stops the publish; ``warning`` does not.

    ``code`` is a stable code for the problem, such as ``unknown_tool``. ``node_id`` and ``edge_id``
    name the step or connection it is about, or are None.
    """

    level: str | None = api_field("level", to_str)
    code: str | None = api_field("code", to_str)
    message: str | None = api_field("message", to_str)
    node_id: str | None = api_field("nodeId", to_str)
    edge_id: str | None = api_field("edgeId", to_str)


@dataclass(frozen=True, slots=True, kw_only=True)
class WorkflowPublishResult(Model):
    """What ``agents.workflow.publish()`` did.

    ``published`` is False when a finding has level ``error``; nothing changed then, and ``version``
    and ``published_at`` are None. ``findings`` is empty when every check passed.
    """

    published: bool | None = api_field("published", to_bool)
    version: int | None = api_field("version", to_int)
    published_at: datetime | None = api_field("publishedAt", to_datetime)
    findings: tuple[WorkflowFinding, ...] | None = api_field("findings", to_models(WorkflowFinding))


@dataclass(frozen=True, slots=True, kw_only=True)
class WorkflowRemoved(Model):
    """The answer of ``agents.workflow.remove()``: ``removed`` is True, also when there was no workflow."""

    removed: bool | None = api_field("removed", to_bool)


# --- Client tools and variables -----------------------------------------------------------------


@dataclass(frozen=True, slots=True, kw_only=True)
class ClientToolDefinitionParameter(Model):
    """One argument of a client tool. ``type`` is open: ``string``, ``number``, ``boolean`` or ``enum``.

    ``enum_values`` are the allowed values for ``enum``. ``value`` is a fixed value the model never
    chooses; it may use ``{{ variable }}``.
    """

    name: str | None = api_field("name", to_str)
    type: str | None = api_field("type", to_str)
    description: str | None = api_field("description", to_str)
    required: bool | None = api_field("required", to_bool)
    enum_values: tuple[str, ...] | None = api_field("enumValues", to_strs)
    value: str | None = api_field("value", to_str)


@dataclass(frozen=True, slots=True, kw_only=True)
class ClientToolDefinition(Model):
    """A tool your app runs during a call: the agent asks your app over the call's room and uses its answer.

    With ``expects_response`` False the agent goes on at once; otherwise it waits up to
    ``timeout_seconds``. ``assignments`` are the answer fields saved into the agent's state
    variables after a successful call.
    """

    name: str | None = api_field("name", to_str)
    description: str | None = api_field("description", to_str)
    parameters: tuple[ClientToolDefinitionParameter, ...] | None = api_field(
        "parameters", to_models(ClientToolDefinitionParameter)
    )
    expects_response: bool | None = api_field("expectsResponse", to_bool)
    timeout_seconds: float | None = api_field("timeoutSeconds", to_float)
    assignments: tuple[ToolAssignment, ...] | None = api_field("assignments", to_models(ToolAssignment))


@dataclass(frozen=True, slots=True, kw_only=True)
class VariableUsage(Model):
    """A declared variable and every place that uses it; ``used_in`` is empty when nothing does.

    Places are open, such as ``systemPrompt``, ``firstMessage``, ``openingInstructions``,
    ``greetingPreset:<key>:<language>``, ``clientTool:<name>``, ``workflow`` or ``tool:<name>``
    (a workspace tool attached to the agent).
    """

    name: str | None = api_field("name", to_str)
    used_in: tuple[str, ...] | None = api_field("usedIn", to_strs)


# --- Widget, agent voices and language models ---------------------------------------------------


@dataclass(frozen=True, slots=True, kw_only=True)
class WidgetLook(Model):
    """How the widget looks. ``theme`` is ``light``, ``dark`` or ``auto``; ``position`` is ``end`` or ``start``."""

    theme: str | None = api_field("theme", to_str)
    position: str | None = api_field("position", to_str)


@dataclass(frozen=True, slots=True, kw_only=True)
class AgentWidgetSettings(Model):
    """An agent's website widget settings (``agents.widget.get()``).

    ``public_id`` is not a secret: it goes in the embed snippet and in ``widgets.create_ticket()``.
    ``mode`` is ``public`` (anyone on an allowed site) or ``private`` (visitors with a ticket). Enum
    values are open: expect new ones.
    """

    public_id: str | None = api_field("publicId", to_str)
    enabled: bool | None = api_field("enabled", to_bool)
    mode: str | None = api_field("mode", to_str)
    allowed_origins: tuple[str, ...] | None = api_field("allowedOrigins", to_strs)
    look: WidgetLook | None = api_field("look", to_model(WidgetLook))


@dataclass(frozen=True, slots=True, kw_only=True)
class VoiceDisplayName(Model):
    """A voice's name to show, in English and Arabic."""

    en: str | None = api_field("en", to_str)
    ar: str | None = api_field("ar", to_str)


@dataclass(frozen=True, slots=True, kw_only=True)
class AgentVoice(Model):
    """A voice an agent can speak with. Pass ``id`` as ``voice_id`` in the agent's ``voices``.

    ``type`` is ``public`` for EchoNova voices and ``cloned`` for this workspace's clones. Enum values
    are open: expect new ones.
    """

    id: str = api_field("id", to_str, required=True)
    name: str | None = api_field("name", to_str)
    display_name: VoiceDisplayName | None = api_field("displayName", to_model(VoiceDisplayName))
    dialect: str | None = api_field("dialect", to_str)
    gender: str | None = api_field("gender", to_str)
    language: str | None = api_field("language", to_str)
    type: str | None = api_field("type", to_str)


@dataclass(frozen=True, slots=True, kw_only=True)
class LlmModel(Model):
    """A language model an agent can think with. Pass ``model`` as ``llm_model``.

    ``deprecates_at`` is the planned retirement time as the API sent it (a number), or None when no date is set.
    """

    provider: str | None = api_field("provider", to_str)
    model: str | None = api_field("model", to_str)
    label: str | None = api_field("label", to_str)
    deprecates_at: float | None = api_field("deprecatesAt", to_float)


@dataclass(frozen=True, slots=True, kw_only=True)
class TokenPrices(Model):
    """Credits per million tokens. ``cached_input`` and ``cache_write`` are None when the model has no such price."""

    input: float | None = api_field("input", to_float)
    output: float | None = api_field("output", to_float)
    cached_input: float | None = api_field("cachedInput", to_float)
    cache_write: float | None = api_field("cacheWrite", to_float)


@dataclass(frozen=True, slots=True, kw_only=True)
class LlmEstimate(Model):
    """What one model costs this workspace in credits.

    Every price is None when the workspace has no usable rate card. ``credits_per_minute`` is per minute
    of a voice call.
    """

    model: str | None = api_field("model", to_str)
    credits_per_minute: float | None = api_field("creditsPerMinute", to_float)
    credits_per_million_on_your_plan: TokenPrices | None = api_field(
        "creditsPerMillionOnYourPlan", to_model(TokenPrices)
    )
    credits_per_million_at_current_rate: TokenPrices | None = api_field(
        "creditsPerMillionAtCurrentRate", to_model(TokenPrices)
    )
