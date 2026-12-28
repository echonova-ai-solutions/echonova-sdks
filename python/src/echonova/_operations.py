"""Every REST operation the SDK calls, with its default timeouts.

``name`` is the SDK method (as in ``spec/mapping.json``). It also names the
operation's rate-limit bucket: the API counts requests per key per endpoint.
``idempotency_key`` marks the operations that accept an ``Idempotency-Key``
(``"idempotency_key": true`` in the mapping): the SDK sends one on every call,
and retries them with the ``POST_IDEMPOTENT`` column (ADR 0014).
"""

from __future__ import annotations

from dataclasses import dataclass


@dataclass(frozen=True, slots=True)
class Operation:
    name: str
    method: str
    path: str
    write_timeout: float
    read_timeout: float
    envelope: bool = True  # False when a 2xx body is the raw file (transcript export)
    secret_response: bool = False  # the 2xx body carries a secret: never copy it into an error's raw_body
    idempotency_key: bool = False  # accepts an Idempotency-Key header


def _op(
    name: str,
    method: str,
    path: str,
    write: float = 10.0,
    read: float = 30.0,
    *,
    envelope: bool = True,
    secret_response: bool = False,
    idempotency_key: bool = False,
) -> Operation:
    return Operation(name, method, path, write, read, envelope, secret_response, idempotency_key)


# Read 240 s: above the 220 s after which the API answers 202 Processing, so the 202 arrives first (ADR 0014).
TTS_GENERATE = _op("text_to_speech.generate", "POST", "/v1/text-to-speech/sync", read=240, idempotency_key=True)
TTS_JOBS_CREATE = _op("text_to_speech.jobs.create", "POST", "/v1/text-to-speech", idempotency_key=True)
TTS_VOICES_LIST = _op("text_to_speech.voices.list", "GET", "/v1/text-to-speech/voices")
TTS_JOBS_LIST = _op("text_to_speech.jobs.list", "GET", "/v1/text-to-speech/jobs")
TTS_JOBS_GET = _op("text_to_speech.jobs.get", "GET", "/v1/text-to-speech/jobs/{jobId}")
TTS_JOBS_DELETE = _op("text_to_speech.jobs.delete", "DELETE", "/v1/text-to-speech/jobs/{jobId}")
TTS_CREATE_STREAM_TOKEN = _op(
    "text_to_speech.create_stream_token", "POST", "/v1/text-to-speech/stream-tokens", secret_response=True
)

STT_TRANSCRIBE = _op(
    "speech_to_text.transcribe", "POST", "/v1/speech-to-text/sync", write=60, read=600, idempotency_key=True
)
STT_JOBS_CREATE = _op(
    "speech_to_text.jobs.create", "POST", "/v1/speech-to-text", write=60, read=120, idempotency_key=True
)
STT_JOBS_LIST = _op("speech_to_text.jobs.list", "GET", "/v1/speech-to-text/jobs")
STT_JOBS_GET = _op("speech_to_text.jobs.get", "GET", "/v1/speech-to-text/jobs/{jobId}")
STT_JOBS_DELETE = _op("speech_to_text.jobs.delete", "DELETE", "/v1/speech-to-text/jobs/{jobId}")
STT_JOBS_EXPORT = _op(
    "speech_to_text.jobs.export", "GET", "/v1/speech-to-text/jobs/{jobId}/export", read=60, envelope=False
)
STT_CREATE_STREAM_TOKEN = _op(
    "speech_to_text.create_stream_token", "POST", "/v1/speech-to-text/stream-tokens", secret_response=True
)

CLEAN = _op("sound_cleaning.clean", "POST", "/v1/sound-cleaning", write=60, read=600, idempotency_key=True)
CLEAN_JOBS_LIST = _op("sound_cleaning.jobs.list", "GET", "/v1/sound-cleaning/jobs")
CLEAN_JOBS_GET = _op("sound_cleaning.jobs.get", "GET", "/v1/sound-cleaning/jobs/{jobId}")
CLEAN_JOBS_DELETE = _op("sound_cleaning.jobs.delete", "DELETE", "/v1/sound-cleaning/jobs/{jobId}")

WIDGETS_CREATE_TICKET = _op("widgets.create_ticket", "POST", "/v1/widgets/{publicId}/tickets", secret_response=True)

AGENT_SESSIONS_START = _op(
    "agents.sessions.start", "POST", "/v1/agents/{agentId}/sessions", secret_response=True, idempotency_key=True
)
AGENT_SESSIONS_LIST = _op("agents.sessions.list", "GET", "/v1/agents/{agentId}/sessions")
AGENT_SESSIONS_GET = _op("agents.sessions.get", "GET", "/v1/agents/{agentId}/sessions/{sessionId}")
AGENT_SESSIONS_END = _op("agents.sessions.end", "POST", "/v1/agents/{agentId}/sessions/{sessionId}/end")

AGENTS_LIST = _op("agents.list", "GET", "/v1/agents")
AGENTS_CREATE = _op("agents.create", "POST", "/v1/agents", idempotency_key=True)
AGENTS_COMPARE = _op("agents.compare", "GET", "/v1/agents/compare")
AGENTS_GET = _op("agents.get", "GET", "/v1/agents/{agentId}")
AGENTS_UPDATE = _op("agents.update", "PATCH", "/v1/agents/{agentId}")
AGENTS_DUPLICATE = _op("agents.duplicate", "POST", "/v1/agents/{agentId}/duplicate", idempotency_key=True)
AGENTS_ARCHIVE = _op("agents.archive", "POST", "/v1/agents/{agentId}/archive")
AGENTS_RESTORE = _op("agents.restore", "POST", "/v1/agents/{agentId}/restore")
AGENT_CONVERSATIONS_LIST = _op("agents.conversations.list", "GET", "/v1/agents/{agentId}/conversations")
AGENT_CONVERSATIONS_GET = _op("agents.conversations.get", "GET", "/v1/agents/{agentId}/conversations/{sessionId}")
AGENT_CONVERSATIONS_TRANSCRIPT = _op(
    "agents.conversations.transcript", "GET", "/v1/agents/{agentId}/conversations/{sessionId}/transcript"
)
AGENT_CONVERSATIONS_RECORDING = _op(
    "agents.conversations.recording",
    "GET",
    "/v1/agents/{agentId}/conversations/{sessionId}/recording",
    secret_response=True,  # the signed url
)
AGENT_TEST_RUNS_LIST = _op("agents.test_runs.list", "GET", "/v1/agents/{agentId}/test-runs")
AGENT_TEST_RUNS_GET = _op("agents.test_runs.get", "GET", "/v1/agents/{agentId}/test-runs/{testRunId}")
AGENT_KNOWLEDGE_LIST = _op("agents.knowledge.list", "GET", "/v1/agents/{agentId}/knowledge")
AGENT_KNOWLEDGE_ADD_TEXT = _op("agents.knowledge.add_text", "POST", "/v1/agents/{agentId}/knowledge/text")
AGENT_KNOWLEDGE_ADD_WEB = _op("agents.knowledge.add_web", "POST", "/v1/agents/{agentId}/knowledge/web")
AGENT_KNOWLEDGE_SET_RAG = _op("agents.knowledge.set_rag", "PATCH", "/v1/agents/{agentId}/rag")
AGENT_TOOLS_LIST = _op("agents.tools.list", "GET", "/v1/agents/{agentId}/tools")
AGENT_TOOLS_ATTACH = _op("agents.tools.attach", "POST", "/v1/agents/{agentId}/tools/attach")
AGENT_TOOLS_DETACH = _op("agents.tools.detach", "POST", "/v1/agents/{agentId}/tools/detach")
AGENT_TOOLS_SET_ASSIGNMENTS = _op(
    "agents.tools.set_assignments", "PUT", "/v1/agents/{agentId}/tools/{toolId}/assignments"
)
AGENT_WORKFLOW_GET = _op("agents.workflow.get", "GET", "/v1/agents/{agentId}/workflow")
AGENT_WORKFLOW_SAVE_DRAFT = _op("agents.workflow.save_draft", "PUT", "/v1/agents/{agentId}/workflow/draft")
AGENT_WORKFLOW_PUBLISH = _op("agents.workflow.publish", "POST", "/v1/agents/{agentId}/workflow/publish")
AGENT_WORKFLOW_DISCARD = _op("agents.workflow.discard", "POST", "/v1/agents/{agentId}/workflow/discard")
AGENT_WORKFLOW_REMOVE = _op("agents.workflow.remove", "DELETE", "/v1/agents/{agentId}/workflow")
AGENT_CLIENT_TOOLS_LIST = _op("agents.client_tools.list", "GET", "/v1/agents/{agentId}/client-tools")
AGENT_CLIENT_TOOLS_CREATE = _op("agents.client_tools.create", "POST", "/v1/agents/{agentId}/client-tools")
AGENT_CLIENT_TOOLS_UPDATE = _op("agents.client_tools.update", "PATCH", "/v1/agents/{agentId}/client-tools/{name}")
AGENT_CLIENT_TOOLS_REMOVE = _op("agents.client_tools.remove", "DELETE", "/v1/agents/{agentId}/client-tools/{name}")
AGENT_GREETING_PRESETS_LIST = _op("agents.greeting_presets.list", "GET", "/v1/agents/{agentId}/greeting-presets")
AGENT_GREETING_PRESETS_PUT = _op("agents.greeting_presets.put", "PUT", "/v1/agents/{agentId}/greeting-presets/{key}")
AGENT_GREETING_PRESETS_REMOVE = _op(
    "agents.greeting_presets.remove", "DELETE", "/v1/agents/{agentId}/greeting-presets/{key}"
)
AGENT_VARIABLES_USAGE = _op("agents.variables.usage", "GET", "/v1/agents/{agentId}/variable-usage")
AGENT_VARIABLES_RENAME = _op("agents.variables.rename", "POST", "/v1/agents/{agentId}/variables/{name}/rename")
AGENT_WIDGET_GET = _op("agents.widget.get", "GET", "/v1/agents/{agentId}/widget")
AGENT_VOICES_LIST = _op("agent_voices.list", "GET", "/v1/agent-voices")
LLM_MODELS = _op("llm.models", "GET", "/v1/llm/models")
LLM_ESTIMATE = _op("llm.estimate", "GET", "/v1/llm/estimate")
TOOLS_LIST = _op("tools.list", "GET", "/v1/tools")
TOOLS_GET = _op("tools.get", "GET", "/v1/tools/{toolId}")
TOOLS_CREATE_WEBHOOK = _op("tools.create_webhook", "POST", "/v1/tools/webhook", idempotency_key=True)
TOOLS_CREATE_OPENAPI = _op("tools.create_openapi", "POST", "/v1/tools/openapi", idempotency_key=True)
TOOLS_PREVIEW_OPENAPI = _op("tools.preview_openapi", "POST", "/v1/tools/openapi/preview")
SECRETS_LIST = _op("secrets.list", "GET", "/v1/secrets")
AUTH_CONNECTIONS_LIST = _op("auth_connections.list", "GET", "/v1/auth-connections")

ALL = (
    TTS_GENERATE,
    TTS_JOBS_CREATE,
    TTS_VOICES_LIST,
    TTS_JOBS_LIST,
    TTS_JOBS_GET,
    TTS_JOBS_DELETE,
    TTS_CREATE_STREAM_TOKEN,
    STT_TRANSCRIBE,
    STT_JOBS_CREATE,
    STT_JOBS_LIST,
    STT_JOBS_GET,
    STT_JOBS_DELETE,
    STT_JOBS_EXPORT,
    STT_CREATE_STREAM_TOKEN,
    CLEAN,
    CLEAN_JOBS_LIST,
    CLEAN_JOBS_GET,
    CLEAN_JOBS_DELETE,
    WIDGETS_CREATE_TICKET,
    AGENT_SESSIONS_START,
    AGENT_SESSIONS_LIST,
    AGENT_SESSIONS_GET,
    AGENT_SESSIONS_END,
    AGENTS_LIST,
    AGENTS_CREATE,
    AGENTS_COMPARE,
    AGENTS_GET,
    AGENTS_UPDATE,
    AGENTS_DUPLICATE,
    AGENTS_ARCHIVE,
    AGENTS_RESTORE,
    AGENT_CONVERSATIONS_LIST,
    AGENT_CONVERSATIONS_GET,
    AGENT_CONVERSATIONS_TRANSCRIPT,
    AGENT_CONVERSATIONS_RECORDING,
    AGENT_TEST_RUNS_LIST,
    AGENT_TEST_RUNS_GET,
    AGENT_KNOWLEDGE_LIST,
    AGENT_KNOWLEDGE_ADD_TEXT,
    AGENT_KNOWLEDGE_ADD_WEB,
    AGENT_KNOWLEDGE_SET_RAG,
    AGENT_TOOLS_LIST,
    AGENT_TOOLS_ATTACH,
    AGENT_TOOLS_DETACH,
    AGENT_TOOLS_SET_ASSIGNMENTS,
    AGENT_WORKFLOW_GET,
    AGENT_WORKFLOW_SAVE_DRAFT,
    AGENT_WORKFLOW_PUBLISH,
    AGENT_WORKFLOW_DISCARD,
    AGENT_WORKFLOW_REMOVE,
    AGENT_CLIENT_TOOLS_LIST,
    AGENT_CLIENT_TOOLS_CREATE,
    AGENT_CLIENT_TOOLS_UPDATE,
    AGENT_CLIENT_TOOLS_REMOVE,
    AGENT_GREETING_PRESETS_LIST,
    AGENT_GREETING_PRESETS_PUT,
    AGENT_GREETING_PRESETS_REMOVE,
    AGENT_VARIABLES_USAGE,
    AGENT_VARIABLES_RENAME,
    AGENT_WIDGET_GET,
    AGENT_VOICES_LIST,
    LLM_MODELS,
    LLM_ESTIMATE,
    TOOLS_LIST,
    TOOLS_GET,
    TOOLS_CREATE_WEBHOOK,
    TOOLS_CREATE_OPENAPI,
    TOOLS_PREVIEW_OPENAPI,
    SECRETS_LIST,
    AUTH_CONNECTIONS_LIST,
)

# Signed-URL downloads go to storage, not the API: no bucket, generous read timeout.
DOWNLOAD_WRITE_TIMEOUT = 10.0
DOWNLOAD_READ_TIMEOUT = 60.0
