#!/usr/bin/env python3
"""Build spec/mapping.json: every API operation, parameter and stream message,
with its name in each SDK.

The SDK method names are curated in SDK_METHODS and STREAM_MESSAGES below.
Parameter names are derived (Python: snake_case; TypeScript and Dart: camelCase)
with overrides in RENAMES (by API name) and PARAM_RENAMES (one operation's parameter).
The build fails if the vendored spec has an
operation or stream message that has no SDK name and is not in EXCLUDED, so a
new endpoint can't slip past the SDKs unnoticed.
"""

from __future__ import annotations

import json
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
OPENAPI = ROOT / "spec" / "openapi.json"
ASYNCAPI = ROOT / "spec" / "asyncapi.json"
OUT = ROOT / "spec" / "mapping.json"

# operationId -> (python, typescript/dart) method path on the client
SDK_METHODS: dict[str, tuple[str, str]] = {
    "V1TtsController_generateSync": ("text_to_speech.generate", "textToSpeech.generate"),
    "V1TtsController_generateAsync": ("text_to_speech.jobs.create", "textToSpeech.jobs.create"),
    "V1TtsController_listVoices": ("text_to_speech.voices.list", "textToSpeech.voices.list"),
    "V1TtsController_listJobs": ("text_to_speech.jobs.list", "textToSpeech.jobs.list"),
    "V1TtsController_getJob": ("text_to_speech.jobs.get", "textToSpeech.jobs.get"),
    "V1TtsController_deleteJob": ("text_to_speech.jobs.delete", "textToSpeech.jobs.delete"),
    "V1SttController_transcribeSync": ("speech_to_text.transcribe", "speechToText.transcribe"),
    "V1SttController_transcribe": ("speech_to_text.jobs.create", "speechToText.jobs.create"),
    "V1SttController_listJobs": ("speech_to_text.jobs.list", "speechToText.jobs.list"),
    "V1SttController_getJob": ("speech_to_text.jobs.get", "speechToText.jobs.get"),
    "V1SttController_deleteJob": ("speech_to_text.jobs.delete", "speechToText.jobs.delete"),
    "V1SttController_exportJob": ("speech_to_text.jobs.export", "speechToText.jobs.export"),
    "V1CleanController_clean": ("sound_cleaning.clean", "soundCleaning.clean"),
    "V1CleanController_listJobs": ("sound_cleaning.jobs.list", "soundCleaning.jobs.list"),
    "V1CleanController_getJob": ("sound_cleaning.jobs.get", "soundCleaning.jobs.get"),
    "V1CleanController_deleteJob": ("sound_cleaning.jobs.delete", "soundCleaning.jobs.delete"),
    "V1WidgetsController_mint": ("widgets.create_ticket", "widgets.createTicket"),
    "V1AgentSessionsController_startSession": ("agents.sessions.start", "agents.sessions.start"),
    "V1AgentSessionsController_listSessions": ("agents.sessions.list", "agents.sessions.list"),
    "V1AgentSessionsController_getSession": ("agents.sessions.get", "agents.sessions.get"),
    "V1AgentSessionsController_endSession": ("agents.sessions.end", "agents.sessions.end"),
    "V1AgentsController_listAgents": ("agents.list", "agents.list"),
    "V1AgentsWriteController_createAgent": ("agents.create", "agents.create"),
    "V1AgentsController_compareAgents": ("agents.compare", "agents.compare"),
    "V1AgentsController_getAgent": ("agents.get", "agents.get"),
    "V1AgentsWriteController_updateAgent": ("agents.update", "agents.update"),
    "V1AgentsWriteController_duplicateAgent": ("agents.duplicate", "agents.duplicate"),
    "V1AgentsWriteController_archiveAgent": ("agents.archive", "agents.archive"),
    "V1AgentsWriteController_restoreAgent": ("agents.restore", "agents.restore"),
    "V1AgentsController_listConversations": ("agents.conversations.list", "agents.conversations.list"),
    "V1AgentsController_getConversation": ("agents.conversations.get", "agents.conversations.get"),
    "V1AgentsController_getTranscript": ("agents.conversations.transcript", "agents.conversations.transcript"),
    "V1AgentsController_getRecordingLink": ("agents.conversations.recording", "agents.conversations.recording"),
    "V1AgentsController_listTestRuns": ("agents.test_runs.list", "agents.testRuns.list"),
    "V1AgentsController_getTestRun": ("agents.test_runs.get", "agents.testRuns.get"),
    "V1AgentsController_listKnowledge": ("agents.knowledge.list", "agents.knowledge.list"),
    "V1AgentsWriteController_addTextKnowledge": ("agents.knowledge.add_text", "agents.knowledge.addText"),
    "V1AgentsWriteController_addWebKnowledge": ("agents.knowledge.add_web", "agents.knowledge.addWeb"),
    "V1AgentsWriteController_setRag": ("agents.knowledge.set_rag", "agents.knowledge.setRag"),
    "V1AgentsController_getAgentTools": ("agents.tools.list", "agents.tools.list"),
    "V1AgentsWriteController_attachTools": ("agents.tools.attach", "agents.tools.attach"),
    "V1AgentsWriteController_detachTools": ("agents.tools.detach", "agents.tools.detach"),
    "V1AgentsWriteController_setToolAssignments": ("agents.tools.set_assignments", "agents.tools.setAssignments"),
    "V1ToolsController_listTools": ("tools.list", "tools.list"),
    "V1ToolsController_getTool": ("tools.get", "tools.get"),
    "V1ToolsController_createWebhookTool": ("tools.create_webhook", "tools.createWebhook"),
    "V1ToolsController_createOpenApiTool": ("tools.create_openapi", "tools.createOpenApi"),
    "V1ToolsController_previewOpenApiTool": ("tools.preview_openapi", "tools.previewOpenApi"),
    "V1ToolsController_listSecrets": ("secrets.list", "secrets.list"),
    "V1ToolsController_listAuthConnections": ("auth_connections.list", "authConnections.list"),
    "V1AgentWorkflowController_get": ("agents.workflow.get", "agents.workflow.get"),
    "V1AgentWorkflowController_saveDraft": ("agents.workflow.save_draft", "agents.workflow.saveDraft"),
    "V1AgentWorkflowController_publish": ("agents.workflow.publish", "agents.workflow.publish"),
    "V1AgentWorkflowController_discard": ("agents.workflow.discard", "agents.workflow.discard"),
    "V1AgentWorkflowController_remove": ("agents.workflow.remove", "agents.workflow.remove"),
    "V1AgentClientToolsController_list": ("agents.client_tools.list", "agents.clientTools.list"),
    "V1AgentClientToolsController_create": ("agents.client_tools.create", "agents.clientTools.create"),
    "V1AgentClientToolsController_update": ("agents.client_tools.update", "agents.clientTools.update"),
    "V1AgentClientToolsController_remove": ("agents.client_tools.remove", "agents.clientTools.remove"),
    "V1GreetingPresetsController_list": ("agents.greeting_presets.list", "agents.greetingPresets.list"),
    "V1GreetingPresetsController_put": ("agents.greeting_presets.put", "agents.greetingPresets.put"),
    "V1GreetingPresetsController_remove": ("agents.greeting_presets.remove", "agents.greetingPresets.remove"),
    "V1AgentsController_variableUsage": ("agents.variables.usage", "agents.variables.usage"),
    "V1AgentsWriteController_renameVariable": ("agents.variables.rename", "agents.variables.rename"),
    "V1AgentsController_getWidget": ("agents.widget.get", "agents.widget.get"),
    "V1AgentsController_listAgentVoices": ("agent_voices.list", "agentVoices.list"),
    "V1AgentsController_listLlmModels": ("llm.models", "llm.models"),
    "V1AgentsController_estimateLlm": ("llm.estimate", "llm.estimate"),
}

# Operations the SDKs have before the published spec does: (method, path, python, typescript/dart).
# When the spec gets one, the build fails until it is moved to SDK_METHODS.
NOT_PUBLISHED_YET: dict[str, tuple[str, str, str, str]] = {
    "V1TtsController_createStreamToken": (
        "POST", "/v1/text-to-speech/stream-tokens",
        "text_to_speech.create_stream_token", "textToSpeech.createStreamToken",
    ),
    "V1SttController_createStreamToken": (
        "POST", "/v1/speech-to-text/stream-tokens",
        "speech_to_text.create_stream_token", "speechToText.createStreamToken",
    ),
}

# Operations deliberately not exposed, with the reason (shown by the coverage gate).
# Added to the published spec on 2026-12-16 (subscription, dialect classification); not in the SDKs yet.
NOT_YET = "added to the published spec on 2026-12-16; not in the SDKs yet"
EXCLUDED: dict[str, str] = {
    "V1SubscriptionController_getSubscription": NOT_YET,
    "V1DialectClassificationController_classify": NOT_YET,
    "V1DialectClassificationController_listDialects": NOT_YET,
    "V1DialectClassificationController_listJobs": NOT_YET,
    "V1DialectClassificationController_getJob": NOT_YET,
    "V1DialectClassificationController_deleteJob": NOT_YET,
    "V1DialectClassificationController_getAudio": NOT_YET,
}

# Stream channels and messages deliberately not exposed yet, with the reason.
EXCLUDED_CHANNELS: dict[str, str] = {}
EXCLUDED_STREAM_MESSAGES: dict[str, str] = {}

# AsyncAPI message -> (python, typescript/dart) SDK surface
STREAM_MESSAGES: dict[str, tuple[str, str]] = {
    "ttsSynthesize": ("TtsSession.synthesize", "TtsSession.synthesize"),
    "ttsCancel": ("TtsSession.cancel / Synthesis.cancel", "TtsSession.cancel / Synthesis.cancel"),
    "ping": ("keepalive (automatic)", "keepalive (automatic)"),
    "pong": ("keepalive (automatic)", "keepalive (automatic)"),
    "ttsStart": ("Synthesis.sample_rate / Synthesis.metrics", "Synthesis.sampleRate / Synthesis.metrics"),
    "ttsAudio": ("iter(Synthesis)", "for await (Synthesis)"),
    "ttsDone": ("Synthesis.result()", "Synthesis.result"),
    "ttsCancelled": ("Synthesis.result().outcome", "Synthesis.result.outcome"),
    "error": ("StreamErrorEvent / exceptions", "StreamErrorEvent / exceptions"),
    "sttAudio": ("SttSession.send_audio", "SttSession.sendAudio"),
    "sttEndSegment": ("SttSession.end_segment", "SttSession.endSegment"),
    "sttTerminology": ("SttSession.set_terminology", "SttSession.setTerminology"),
    "sttStop": ("SttSession.stop", "SttSession.stop"),
    "sttSessionStarted": ("SttSession.session_id / connect()", "SttSession.sessionId / connect()"),
    "sttTranscript": ("Transcript event", "TranscriptEvent"),
    "sttTerminologySet": ("TerminologySet event", "TerminologySetEvent"),
    "sttSessionEnded": ("SessionEnded event / SttSession.stop() result", "SessionEndedEvent / SttSession.stop()"),
    "sttSessionSaved": ("SessionSaved event / SessionSummary.job_id", "SessionSavedEvent / SessionSummary.jobId"),
    # The live stream (sttLiveStream): audio, stop, session.ended and session.saved are shared with sttStream.
    "sttLiveSessionStarted": ("SttLiveSession.session_id / connect_live()", "SttLiveSession.sessionId / connectLive()"),
    "sttLiveEndSegment": ("SttLiveSession.finish_sentence", "SttLiveSession.finishSentence"),
    "sttTranscriptPartial": ("PartialTranscript event", "PartialTranscriptEvent"),
    "sttLiveTranscript": ("Transcript event", "TranscriptEvent"),
}

# API name -> explicit SDK names where the derived ones are wrong or ambiguous.
RENAMES: dict[str, dict[str, str]] = {
    "jobId": {"python": "job_id", "ts": "jobId"},
    "format": {"python": "format", "ts": "format"},
    # TypeScript takes it in the request options object; Dart only through RequestOptions.
    "Idempotency-Key": {"python": "idempotency_key", "ts": "idempotencyKey", "dart": "RequestOptions.idempotencyKey"},
}


# (operationId, where, API name) -> SDK names for one parameter of one operation, where two would clash.
PARAM_RENAMES: dict[tuple[str, str, str], dict[str, str]] = {
    # The path {name} picks the tool; the body name renames it.
    ("V1AgentClientToolsController_update", "json", "name"): {"python": "new_name", "ts": "newName"},
}


def snake(name: str) -> str:
    return re.sub(r"(?<=[a-z0-9])([A-Z])", r"_\1", name).lower()


def camel(name: str) -> str:
    head, *rest = name.split("_")
    return head + "".join(part[:1].upper() + part[1:] for part in rest)


def names(api_name: str, override: dict[str, str] | None = None) -> dict[str, str]:
    override = override or RENAMES.get(api_name, {})
    ts = override.get("ts", camel(api_name) if "_" in api_name else api_name)
    return {"python": override.get("python", snake(api_name)), "ts": ts, "dart": override.get("dart", ts)}


def resolve(spec: dict, schema: dict) -> dict:
    if "$ref" in schema:
        return resolve(spec, spec["components"]["schemas"][schema["$ref"].rsplit("/", 1)[-1]])
    if "allOf" in schema:
        merged: dict = {"properties": {}, "required": []}
        for part in schema["allOf"]:
            sub = resolve(spec, part)
            merged["properties"].update(sub.get("properties", {}))
            merged["required"] += sub.get("required", [])
        return merged
    return schema


def main() -> int:
    openapi = json.loads(OPENAPI.read_text(encoding="utf-8"))
    asyncapi = json.loads(ASYNCAPI.read_text(encoding="utf-8"))
    problems: list[str] = []
    operations = {}

    for path, items in openapi["paths"].items():
        for method, operation in items.items():
            if method not in ("get", "post", "put", "patch", "delete"):
                continue
            op_id = operation["operationId"]
            if op_id in EXCLUDED:
                operations[op_id] = {"method": method.upper(), "path": path, "excluded": EXCLUDED[op_id]}
                continue
            if op_id not in SDK_METHODS:
                problems.append(f"operation {op_id} ({method.upper()} {path}) has no SDK method and is not excluded")
                continue
            params = []
            for parameter in operation.get("parameters", []):
                params.append({"api": parameter["name"], "in": parameter["in"],
                               "required": bool(parameter.get("required")), **names(parameter["name"])})
            for content_type, content in operation.get("requestBody", {}).get("content", {}).items():
                schema = resolve(openapi, content["schema"])
                where = "json" if content_type == "application/json" else "form"
                for prop in schema.get("properties", {}):
                    params.append({"api": prop, "in": where, "required": prop in schema.get("required", []),
                                   **names(prop, PARAM_RENAMES.get((op_id, where, prop)))})
            python_method, ts_method = SDK_METHODS[op_id]
            operations[op_id] = {
                "method": method.upper(),
                "path": path,
                "sdk": {"python": python_method, "ts": ts_method, "dart": ts_method},
                "params": params,
                # ADR 0014: the SDK sends a key on every call and may retry with it.
                "idempotency_key": any(p["api"] == "Idempotency-Key" and p["in"] == "header" for p in params),
            }

    for op_id in SDK_METHODS:
        if op_id not in operations:
            problems.append(f"SDK_METHODS names {op_id}, which is no longer in the spec")

    for op_id in NOT_PUBLISHED_YET:
        if op_id in operations:
            problems.append(f"{op_id} is in the spec now: remove it from NOT_PUBLISHED_YET")

    messages = {}
    for message in asyncapi["components"]["messages"]:
        if message in EXCLUDED_STREAM_MESSAGES:
            messages[message] = {"excluded": EXCLUDED_STREAM_MESSAGES[message]}
            continue
        if message not in STREAM_MESSAGES:
            problems.append(f"stream message {message} has no SDK surface")
            continue
        python_name, ts_name = STREAM_MESSAGES[message]
        messages[message] = {"python": python_name, "ts": ts_name, "dart": ts_name}

    stream_query = []
    for channel_id, channel in asyncapi["channels"].items():
        if channel_id in EXCLUDED_CHANNELS:
            continue
        query = channel.get("bindings", {}).get("ws", {}).get("query", {})
        for prop in query.get("properties", {}):
            stream_query.append({"channel": channel["address"], "api": prop,
                                 "required": prop in query.get("required", []), **names(prop)})

    if problems:
        print("mapping incomplete:\n  " + "\n  ".join(problems))
        return 1

    OUT.write_text(json.dumps({
        "$comment": "Generated by tools/build_mapping.py from the vendored specs. Edit the tool, not this file.",
        "operations": operations,
        "not_published_yet": {
            op_id: {"method": method, "path": path, "sdk": {"python": python_method, "ts": ts_method, "dart": ts_method}}
            for op_id, (method, path, python_method, ts_method) in NOT_PUBLISHED_YET.items()
        },
        "stream_query": stream_query,
        "stream_messages": messages,
    }, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")
    print(f"wrote {OUT.relative_to(ROOT)}: {len(operations)} operations, {len(messages)} stream messages")
    return 0


if __name__ == "__main__":
    sys.exit(main())
