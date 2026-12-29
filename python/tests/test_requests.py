"""Every operation sends the documented request: method, path, query, JSON or multipart fields."""

from __future__ import annotations

import asyncio
import inspect
import json
import re
from collections.abc import Callable
from dataclasses import dataclass, field
from typing import Any

import httpx
import pytest

from _support import JOB_ID, MP3, WAV, Recorder, envelope_body, load_mapping, make_async_client, make_client
from echonova import AsyncPage, Page, types
from echonova import _operations as ops

JOB = {
    "id": JOB_ID,
    "jobId": JOB_ID,
    "status": "completed",
    "ticket": "wtk_x",
    "deleted": True,
    "createdAt": None,
    "token": "room-token",
}
AGENT_ID = "6650a1b2c3d4e5f6a7b8c9d0"
CLIENT_TOOL: types.ClientTool = {
    "name": "open_cart",
    "description": "Opens the cart screen in the app",
    "parameters": [{"name": "cart_id", "type": "string", "required": True}],
    "expects_response": True,
    "timeout_seconds": 10,
}


def respond(request: httpx.Request) -> httpx.Response:
    path = request.url.path
    if path.endswith("/export"):
        fmt = request.url.params["format"]
        if fmt == "json":
            return httpx.Response(200, json={"id": JOB_ID, "text": "hello"}, headers={"X-Request-Id": "r"})
        return httpx.Response(200, text="1\n00:00:00,000 --> 00:00:01,000\nhello\n", headers={"X-Request-Id": "r"})
    if request.method == "GET" and path.endswith(("/jobs", "/voices", "/v1/agents")):
        return httpx.Response(200, json=envelope_body({"items": [], "total": 0}))
    if request.method == "GET" and path.endswith(("/sessions", "/transcript", "/test-runs", "/knowledge")):
        return httpx.Response(200, json=envelope_body([]))
    if request.method == "GET" and path in ("/v1/tools", "/v1/secrets", "/v1/auth-connections", "/v1/agent-voices"):
        return httpx.Response(200, json=envelope_body({"items": [], "total": 0}))
    if path.endswith("/recording"):
        return httpx.Response(200, json=envelope_body({"url": "https://storage.example.com/r.wav?sig=x"}))
    if request.method == "GET" and path.endswith("/conversations"):
        return httpx.Response(200, json=envelope_body({"items": [], "total": 0}))
    if path == "/v1/llm/models":
        return httpx.Response(200, json=envelope_body([]))
    if "/client-tools" in path or "/greeting-presets" in path or path.endswith("/variable-usage"):
        return httpx.Response(200, json=envelope_body([]))  # these answer with the whole list
    return httpx.Response(200, json=envelope_body(JOB))


@dataclass
class Case:
    name: str
    call: Callable[[Any], Any]
    method: str
    path: str
    query: dict[str, str] = field(default_factory=dict)
    json: dict[str, Any] | None = None
    form: dict[str, str] | None = None
    file: tuple[str, str] | None = None  # (filename, content type)
    result: type | None = None


# An inline OpenAPI document is free-form data: its snake_case keys and nulls must reach the API unchanged.
OPENAPI_DOC: dict[str, Any] = {
    "openapi": "3.0.3",
    "info": {"title": "Orders API", "version": "1.0.0", "x_owner_team": None},
    "paths": {
        "/orders/{order_id}": {
            "get": {
                "operationId": "get_order",
                "parameters": [{"name": "order_id", "in": "path", "required": True, "schema": {"type": "string"}}],
            }
        }
    },
    "components": {"schemas": {"order_status": {"type": "string", "x_internal_name": "status_v2"}}},
}

TERMS: types.Terminology = {"keywords": ["KYC", {"term": "Emirates NBD", "variants": ["امريتس ان بي دي"]}]}

CASES = [
    Case(
        "tts.generate",
        lambda c: c.text_to_speech.generate("مرحبا", voice_id="v1", speed=1.1, num_steps=32, tashkeel=True),
        "POST",
        "/v1/text-to-speech/sync",
        json={"text": "مرحبا", "voiceId": "v1", "speed": 1.1, "numSteps": 32, "tashkeel": True},
        result=types.TtsResult,
    ),
    Case(
        "tts.generate minimal",
        lambda c: c.text_to_speech.generate(text="hi", voice_id="v1"),
        "POST",
        "/v1/text-to-speech/sync",
        json={"text": "hi", "voiceId": "v1"},
    ),
    Case(
        "tts.jobs.create",
        lambda c: c.text_to_speech.jobs.create("hi", voice_id="v1", cfg=3, normalize=False, expressiveness=2),
        "POST",
        "/v1/text-to-speech",
        json={"text": "hi", "voiceId": "v1", "cfg": 3, "normalize": False, "expressiveness": 2},
        result=types.JobInitiated,
    ),
    Case(
        "tts.voices.list",
        lambda c: c.text_to_speech.voices.list(),
        "GET",
        "/v1/text-to-speech/voices",
        result=types.VoiceList,
    ),
    Case(
        "tts.jobs.list",
        lambda c: c.text_to_speech.jobs.list(offset=40, limit=20),
        "GET",
        "/v1/text-to-speech/jobs",
        query={"offset": "40", "limit": "20"},
    ),
    Case("tts.jobs.list defaults", lambda c: c.text_to_speech.jobs.list(), "GET", "/v1/text-to-speech/jobs"),
    Case(
        "tts.jobs.get",
        lambda c: c.text_to_speech.jobs.get(JOB_ID),
        "GET",
        f"/v1/text-to-speech/jobs/{JOB_ID}",
        result=types.TtsJob,
    ),
    Case(
        "tts.jobs.delete",
        lambda c: c.text_to_speech.jobs.delete(JOB_ID),
        "DELETE",
        f"/v1/text-to-speech/jobs/{JOB_ID}",
        result=types.DeleteResult,
    ),
    Case(
        "stt.transcribe",
        lambda c: c.speech_to_text.transcribe(
            ("call.mp3", MP3), language="ar", numbers_as_digits=False, identify_speakers=True, terminology=TERMS
        ),
        "POST",
        "/v1/speech-to-text/sync",
        form={
            "language": "ar",
            "numbers_as_digits": "false",
            "identify_speakers": "true",
            "terminology": json.dumps(TERMS, ensure_ascii=False),
        },
        file=("call.mp3", "audio/mpeg"),
        result=types.SttResult,
    ),
    Case(
        "stt.transcribe minimal",
        lambda c: c.speech_to_text.transcribe(WAV, language="en"),
        "POST",
        "/v1/speech-to-text/sync",
        form={"language": "en"},
        file=("audio.wav", "audio/wav"),
    ),
    Case(
        "stt.transcribe without language",
        lambda c: c.speech_to_text.transcribe(WAV),
        "POST",
        "/v1/speech-to-text/sync",
        form={},  # no language field: the API detects it (auto)
        file=("audio.wav", "audio/wav"),
        result=types.SttResult,
    ),
    Case(
        "stt.transcribe auto",
        lambda c: c.speech_to_text.transcribe(WAV, language="auto", numbers_as_digits=True),
        "POST",
        "/v1/speech-to-text/sync",
        form={"language": "auto", "numbers_as_digits": "true"},
        file=("audio.wav", "audio/wav"),
    ),
    Case(
        "stt.jobs.create without language",
        lambda c: c.speech_to_text.jobs.create(("m.mp3", MP3)),
        "POST",
        "/v1/speech-to-text",
        form={},
        file=("m.mp3", "audio/mpeg"),
        result=types.JobInitiated,
    ),
    Case(
        "stt.jobs.create with JSON-string terminology",
        lambda c: c.speech_to_text.jobs.create(("m.flac", b"fLaC...."), language="en", terminology='{"keywords":[]}'),
        "POST",
        "/v1/speech-to-text",
        form={"language": "en", "terminology": '{"keywords":[]}'},
        file=("m.flac", "audio/flac"),
        result=types.JobInitiated,
    ),
    Case(
        "stt.jobs.list",
        lambda c: c.speech_to_text.jobs.list(limit=100),
        "GET",
        "/v1/speech-to-text/jobs",
        query={"limit": "100"},
    ),
    Case(
        "stt.jobs.get",
        lambda c: c.speech_to_text.jobs.get(JOB_ID),
        "GET",
        f"/v1/speech-to-text/jobs/{JOB_ID}",
        result=types.SttJob,
    ),
    Case(
        "stt.jobs.delete",
        lambda c: c.speech_to_text.jobs.delete(JOB_ID),
        "DELETE",
        f"/v1/speech-to-text/jobs/{JOB_ID}",
    ),
    Case(
        "stt.jobs.export srt",
        lambda c: c.speech_to_text.jobs.export(JOB_ID, format="srt", lang="ar"),
        "GET",
        f"/v1/speech-to-text/jobs/{JOB_ID}/export",
        query={"format": "srt", "lang": "ar"},
        result=str,
    ),
    Case(
        "stt.jobs.export json",
        lambda c: c.speech_to_text.jobs.export(JOB_ID, format="json"),
        "GET",
        f"/v1/speech-to-text/jobs/{JOB_ID}/export",
        query={"format": "json"},
        result=types.TranscriptExport,
    ),
    Case(
        "clean",
        lambda c: c.sound_cleaning.clean(
            ("noisy.wav", WAV), cutoff_freq=80, q_factor=0.707, target_lufs=-16, sample_rate=48000, bit_depth=24
        ),
        "POST",
        "/v1/sound-cleaning",
        form={"cutoffFreq": "80", "qFactor": "0.707", "targetLufs": "-16", "sampleRate": "48000", "bitDepth": "24"},
        file=("noisy.wav", "audio/wav"),
        result=types.CleanJob,
    ),
    Case(
        "clean all options",
        lambda c: c.sound_cleaning.clean(
            ("a.ogg", b"OggS...."),
            true_peak_dbfs=-1,
            comp_thresh_db=-3.8,
            comp_ratio=4,
            comp_attack_ms=5,
            comp_release_ms=50,
        ),
        "POST",
        "/v1/sound-cleaning",
        form={
            "truePeakDbfs": "-1",
            "compThreshDb": "-3.8",
            "compRatio": "4",
            "compAttackMs": "5",
            "compReleaseMs": "50",
        },
        file=("a.ogg", "audio/ogg"),
    ),
    Case(
        "clean.jobs.list",
        lambda c: c.sound_cleaning.jobs.list(offset=0),
        "GET",
        "/v1/sound-cleaning/jobs",
        query={"offset": "0"},
    ),
    Case(
        "clean.jobs.get",
        lambda c: c.sound_cleaning.jobs.get(JOB_ID),
        "GET",
        f"/v1/sound-cleaning/jobs/{JOB_ID}",
        result=types.CleanJob,
    ),
    Case(
        "clean.jobs.delete",
        lambda c: c.sound_cleaning.jobs.delete(JOB_ID),
        "DELETE",
        f"/v1/sound-cleaning/jobs/{JOB_ID}",
    ),
    Case(
        "tts.create_stream_token",
        lambda c: c.text_to_speech.create_stream_token(),
        "POST",
        "/v1/text-to-speech/stream-tokens",
        result=types.StreamToken,
    ),
    Case(
        "stt.create_stream_token",
        lambda c: c.speech_to_text.create_stream_token(),
        "POST",
        "/v1/speech-to-text/stream-tokens",
        result=types.StreamToken,
    ),
    Case(
        "widgets.create_ticket",
        lambda c: c.widgets.create_ticket(
            "wdg_abc", user={"id": "u1", "name": "Sara"}, channel="chat", ttl_seconds=600
        ),
        "POST",
        "/v1/widgets/wdg_abc/tickets",
        json={"user": {"id": "u1", "name": "Sara"}, "channel": "chat", "ttlSeconds": 600},
        result=types.WidgetTicket,
    ),
    Case(
        "widgets.create_ticket with session values",
        lambda c: c.widgets.create_ticket(
            "wdg_abc", variables={"name": "Sara", "secret__crm": "t"}, first_message={"type": "preset", "key": "resume"}
        ),
        "POST",
        "/v1/widgets/wdg_abc/tickets",
        json={
            "variables": {"name": "Sara", "secret__crm": "t"},
            "first_message": {"type": "preset", "key": "resume"},
        },
        result=types.WidgetTicket,
    ),
    Case(
        "widgets.create_ticket empty",
        lambda c: c.widgets.create_ticket("wdg_abc"),
        "POST",
        "/v1/widgets/wdg_abc/tickets",
        json={},
    ),
    Case(
        "agents.sessions.start",
        lambda c: c.agents.sessions.start(AGENT_ID, channel="chat"),
        "POST",
        f"/v1/agents/{AGENT_ID}/sessions",
        json={"channel": "chat"},
        result=types.StartedAgentSession,
    ),
    Case(
        "agents.sessions.start default channel",
        lambda c: c.agents.sessions.start(AGENT_ID),
        "POST",
        f"/v1/agents/{AGENT_ID}/sessions",
        json={},  # the body is required; an omitted channel is voice
    ),
    Case(
        "agents.sessions.start every field",
        lambda c: c.agents.sessions.start(
            AGENT_ID,
            channel="voice",
            language="ar",
            variables={"name": "Sara", "visits": 3, "vip": False},
            first_message={"type": "text", "text": "Welcome back {{ name }}"},
            idle_timeout_seconds=120,
            max_pause_seconds=0,
            client_tools=[CLIENT_TOOL],
            call_type="avatar",
            draft_workflow=False,
            idempotency_key="start-1",
        ),
        "POST",
        f"/v1/agents/{AGENT_ID}/sessions",
        json={
            "channel": "voice",
            "language": "ar",
            "variables": {"name": "Sara", "visits": 3, "vip": False},
            "first_message": {"type": "text", "text": "Welcome back {{ name }}"},
            "idle_timeout_seconds": 120,
            "max_pause_seconds": 0,
            "client_tools": [CLIENT_TOOL],
            "call_type": "avatar",
            "draft_workflow": False,
        },
        result=types.StartedAgentSession,
    ),
    Case(
        "agents.sessions.list",
        lambda c: c.agents.sessions.list(AGENT_ID),
        "GET",
        f"/v1/agents/{AGENT_ID}/sessions",
        query={"status": "active"},
        result=list,
    ),
    Case(
        "agents.sessions.get",
        lambda c: c.agents.sessions.get(AGENT_ID, JOB_ID),
        "GET",
        f"/v1/agents/{AGENT_ID}/sessions/{JOB_ID}",
        result=types.AgentSessionDetail,
    ),
    Case(
        "agents.sessions.end",
        lambda c: c.agents.sessions.end(AGENT_ID, JOB_ID),
        "POST",
        f"/v1/agents/{AGENT_ID}/sessions/{JOB_ID}/end",
        result=types.AgentSessionDetail,
    ),
    Case(
        "agents.list",
        lambda c: c.agents.list(status="archived", q="sales"),
        "GET",
        "/v1/agents",
        query={"status": "archived", "q": "sales"},
        result=Page,
    ),
    Case(
        "agents.list paged",
        lambda c: c.agents.list(offset=20, limit=10),
        "GET",
        "/v1/agents",
        query={"offset": "20", "limit": "10"},
        result=Page,
    ),
    Case("agents.list defaults", lambda c: c.agents.list(), "GET", "/v1/agents", result=Page),
    Case(
        "agents.get",
        lambda c: c.agents.get(AGENT_ID),
        "GET",
        f"/v1/agents/{AGENT_ID}",
        result=types.Agent,
    ),
    Case(
        "agents.create",
        lambda c: c.agents.create(
            name="Sales assistant",
            system_prompt="You are a friendly sales assistant.",
            voices=[{"voice_id": "v1", "language": "ar"}],
            llm_model="model-1",
        ),
        "POST",
        "/v1/agents",
        json={
            "name": "Sales assistant",
            "systemPrompt": "You are a friendly sales assistant.",
            "voices": [{"voiceId": "v1", "language": "ar"}],
            "llmModel": "model-1",
        },
        result=types.Agent,
    ),
    Case(
        "agents.create every field",
        lambda c: c.agents.create(
            name="Support",
            system_prompt="Help {{ name }}.",
            voices=[
                {"voice_id": "v1", "language": "ar", "is_default": True, "speed": 1.1, "num_steps": 32},
                {"voice_id": "v2", "language": "en", "cfg": 2.5, "tashkeel": False, "expressiveness": 2},
            ],
            llm_model="model-1",
            description="Answers support calls",
            first_message="Hello {{ name }}",
            variables=[
                {"name": "name", "kind": "input", "type": "string", "required": True, "default": "there"},
                {"name": "tier", "kind": "state", "type": "enum", "enum_values": ["gold", "silver"]},
            ],
            idempotency_key="create-1",
        ),
        "POST",
        "/v1/agents",
        json={
            "name": "Support",
            "systemPrompt": "Help {{ name }}.",
            "voices": [
                {"voiceId": "v1", "language": "ar", "isDefault": True, "speed": 1.1, "numSteps": 32},
                {"voiceId": "v2", "language": "en", "cfg": 2.5, "tashkeel": False, "expressiveness": 2},
            ],
            "llmModel": "model-1",
            "description": "Answers support calls",
            "firstMessage": "Hello {{ name }}",
            "variables": [
                {"name": "name", "kind": "input", "type": "string", "required": True, "default": "there"},
                {"name": "tier", "kind": "state", "type": "enum", "enumValues": ["gold", "silver"]},
            ],
        },
        result=types.Agent,
    ),
    Case(
        "agents.update one field",
        lambda c: c.agents.update(AGENT_ID, name="Support"),
        "PATCH",
        f"/v1/agents/{AGENT_ID}",
        json={"name": "Support"},
        result=types.Agent,
    ),
    Case(
        "agents.update nested settings",
        lambda c: c.agents.update(
            AGENT_ID,
            description="",
            greeting_mode="generated",
            llm_temperature=0.4,
            llm_reasoning_effort="low",
            settings={
                "record_calls": True,
                "time_zone": "Asia/Dubai",
                "working_hours": {"enabled": True, "start_minute": 540, "end_minute": 1020},
                "limits": {"max_duration_seconds": 600, "concurrency_limit": 5},
                "chat_limits": {"max_messages": 40},
            },
            rag={"enabled": True, "top_k": 4, "min_similarity": 0.6},
            db_tools={"enabled": False, "resource_ids": []},
            sound_tags=True,
            fillers={"enabled": True, "think_sympathy": ["One moment"]},
            interruption={"mode": "fast", "min_speech_seconds": 0.5, "extra_ignore_words": ["yes"]},
            opening={"first_speaker": "caller", "speak_after_seconds": 2.5, "interruptible": False},
            variables_on_missing="reject",
            calls_offered="both",
            avatar={"provider": "anam", "avatar_id": "face-1", "video_quality": "high"},
        ),
        "PATCH",
        f"/v1/agents/{AGENT_ID}",
        json={
            "description": "",
            "greetingMode": "generated",
            "llmTemperature": 0.4,
            "llmReasoningEffort": "low",
            "settings": {
                "recordCalls": True,
                "timeZone": "Asia/Dubai",
                "workingHours": {"enabled": True, "startMinute": 540, "endMinute": 1020},
                "limits": {"maxDurationSeconds": 600, "concurrencyLimit": 5},
                "chatLimits": {"maxMessages": 40},
            },
            "rag": {"enabled": True, "topK": 4, "minSimilarity": 0.6},
            "dbTools": {"enabled": False, "resourceIds": []},
            "soundTags": True,
            "fillers": {"enabled": True, "thinkSympathy": ["One moment"]},
            "interruption": {"mode": "fast", "minSpeechSeconds": 0.5, "extraIgnoreWords": ["yes"]},
            "opening": {"firstSpeaker": "caller", "speakAfterSeconds": 2.5, "interruptible": False},
            "variablesOnMissing": "reject",
            "callsOffered": "both",
            "avatar": {"provider": "anam", "avatarId": "face-1", "videoQuality": "high"},
        },
        result=types.Agent,
    ),
    Case(
        "agents.update removes a cap with null",
        lambda c: c.agents.update(AGENT_ID, settings={"limits": {"concurrency_limit": None}}),
        "PATCH",
        f"/v1/agents/{AGENT_ID}",
        json={"settings": {"limits": {"concurrencyLimit": None}}},
        result=types.Agent,
    ),
    Case(
        "agents.compare",
        lambda c: c.agents.compare([AGENT_ID, JOB_ID]),
        "GET",
        "/v1/agents/compare",
        query={"ids": f"{AGENT_ID},{JOB_ID}"},
        result=types.AgentComparison,
    ),
    Case(
        "agents.duplicate",
        lambda c: c.agents.duplicate(AGENT_ID, name="Support (Arabic)"),
        "POST",
        f"/v1/agents/{AGENT_ID}/duplicate",
        json={"name": "Support (Arabic)"},
        result=types.Agent,
    ),
    Case(
        "agents.duplicate default name",
        lambda c: c.agents.duplicate(AGENT_ID),
        "POST",
        f"/v1/agents/{AGENT_ID}/duplicate",
        json={},  # the body is required; the copy is named after the original
    ),
    Case(
        "agents.archive",
        lambda c: c.agents.archive(AGENT_ID),
        "POST",
        f"/v1/agents/{AGENT_ID}/archive",
        result=types.Agent,
    ),
    Case(
        "agents.restore",
        lambda c: c.agents.restore(AGENT_ID),
        "POST",
        f"/v1/agents/{AGENT_ID}/restore",
        result=types.Agent,
    ),
    Case(
        "agents.conversations.list",
        lambda c: c.agents.conversations.list(AGENT_ID, offset=20, limit=10),
        "GET",
        f"/v1/agents/{AGENT_ID}/conversations",
        query={"offset": "20", "limit": "10"},
        result=Page,
    ),
    Case(
        "agents.conversations.list defaults",
        lambda c: c.agents.conversations.list(AGENT_ID),
        "GET",
        f"/v1/agents/{AGENT_ID}/conversations",
        result=Page,
    ),
    Case(
        "agents.conversations.get",
        lambda c: c.agents.conversations.get(AGENT_ID, JOB_ID),
        "GET",
        f"/v1/agents/{AGENT_ID}/conversations/{JOB_ID}",
        result=types.ConversationDetail,
    ),
    Case(
        "agents.conversations.transcript",
        lambda c: c.agents.conversations.transcript(AGENT_ID, JOB_ID),
        "GET",
        f"/v1/agents/{AGENT_ID}/conversations/{JOB_ID}/transcript",
        result=list,
    ),
    Case(
        "agents.conversations.transcript limit and before",
        lambda c: c.agents.conversations.transcript(AGENT_ID, JOB_ID, limit=50, before="2026-11-02T10:00:00.000Z"),
        "GET",
        f"/v1/agents/{AGENT_ID}/conversations/{JOB_ID}/transcript",
        query={"limit": "50", "before": "2026-11-02T10:00:00.000Z"},
        result=list,
    ),
    Case(
        "agents.conversations.recording",
        lambda c: c.agents.conversations.recording(AGENT_ID, JOB_ID),
        "GET",
        f"/v1/agents/{AGENT_ID}/conversations/{JOB_ID}/recording",
        result=types.RecordingLink,
    ),
    Case(
        "agents.test_runs.list",
        lambda c: c.agents.test_runs.list(AGENT_ID, limit=5),
        "GET",
        f"/v1/agents/{AGENT_ID}/test-runs",
        query={"limit": "5"},
        result=list,
    ),
    Case(
        "agents.test_runs.get",
        lambda c: c.agents.test_runs.get(AGENT_ID, "run_1"),
        "GET",
        f"/v1/agents/{AGENT_ID}/test-runs/run_1",
        result=types.TestRunDetail,
    ),
    Case(
        "agents.knowledge.list",
        lambda c: c.agents.knowledge.list(AGENT_ID),
        "GET",
        f"/v1/agents/{AGENT_ID}/knowledge",
        result=list,
    ),
    Case(
        "agents.knowledge.add_text",
        lambda c: c.agents.knowledge.add_text(
            AGENT_ID, name="Opening hours", content="We are open Sunday to Thursday, 9 am to 5 pm."
        ),
        "POST",
        f"/v1/agents/{AGENT_ID}/knowledge/text",
        json={"name": "Opening hours", "content": "We are open Sunday to Thursday, 9 am to 5 pm."},
        result=types.KnowledgeItem,
    ),
    Case(
        "agents.knowledge.add_web",
        lambda c: c.agents.knowledge.add_web(AGENT_ID, url="https://example.com/faq"),
        "POST",
        f"/v1/agents/{AGENT_ID}/knowledge/web",
        json={"url": "https://example.com/faq"},
        result=types.KnowledgeItem,
    ),
    Case(
        "agents.knowledge.add_web every field",
        lambda c: c.agents.knowledge.add_web(
            AGENT_ID, url="https://example.com/faq", name="FAQ page", type="website", depth=2, max_urls=20
        ),
        "POST",
        f"/v1/agents/{AGENT_ID}/knowledge/web",
        json={"url": "https://example.com/faq", "name": "FAQ page", "type": "website", "depth": 2, "maxUrls": 20},
        result=types.KnowledgeItem,
    ),
    Case(
        "agents.knowledge.set_rag",
        lambda c: c.agents.knowledge.set_rag(AGENT_ID, enabled=True, top_k=5, min_similarity=0.3),
        "PATCH",
        f"/v1/agents/{AGENT_ID}/rag",
        json={"enabled": True, "topK": 5, "minSimilarity": 0.3},
        result=types.RagSettings,
    ),
    Case(
        "agents.knowledge.set_rag off",
        lambda c: c.agents.knowledge.set_rag(AGENT_ID, enabled=False),
        "PATCH",
        f"/v1/agents/{AGENT_ID}/rag",
        json={"enabled": False},
        result=types.RagSettings,
    ),
    Case(
        "agents.tools.list",
        lambda c: c.agents.tools.list(AGENT_ID),
        "GET",
        f"/v1/agents/{AGENT_ID}/tools",
        result=types.AgentToolList,
    ),
    Case(
        "agents.tools.attach",
        lambda c: c.agents.tools.attach(AGENT_ID, ["tl_1", "tl_2"]),
        "POST",
        f"/v1/agents/{AGENT_ID}/tools/attach",
        json={"toolIds": ["tl_1", "tl_2"]},
        result=types.AgentToolList,
    ),
    Case(
        "agents.tools.detach",
        lambda c: c.agents.tools.detach(AGENT_ID, ["tl_1"]),
        "POST",
        f"/v1/agents/{AGENT_ID}/tools/detach",
        json={"toolIds": ["tl_1"]},
        result=types.AgentToolList,
    ),
    Case(
        "agents.tools.set_assignments",
        lambda c: c.agents.tools.set_assignments(
            AGENT_ID, "tl_1", [{"path": "order.status", "variable": "order_status"}]
        ),
        "PUT",
        f"/v1/agents/{AGENT_ID}/tools/tl_1/assignments",
        json={"assignments": [{"path": "order.status", "variable": "order_status"}]},
        result=types.AgentToolList,
    ),
    Case(
        "agents.tools.set_assignments empty removes them",
        lambda c: c.agents.tools.set_assignments(AGENT_ID, "tl_1", []),
        "PUT",
        f"/v1/agents/{AGENT_ID}/tools/tl_1/assignments",
        json={"assignments": []},
        result=types.AgentToolList,
    ),
    Case(
        "tools.list",
        lambda c: c.tools.list(offset=20, limit=10),
        "GET",
        "/v1/tools",
        query={"offset": "20", "limit": "10"},
        result=Page,
    ),
    Case("tools.list defaults", lambda c: c.tools.list(), "GET", "/v1/tools", result=Page),
    Case("tools.get", lambda c: c.tools.get("tl_1"), "GET", "/v1/tools/tl_1", result=types.Tool),
    Case(
        "tools.create_webhook",
        lambda c: c.tools.create_webhook(
            name="Order lookup",
            description="Finds an order by its number.",
            webhook={
                "target": {"url": "https://api.example.com/orders/{orderId}", "method": "GET", "timeout_ms": 10000},
                "parameters": [
                    {
                        "location": "path",
                        "name": "orderId",
                        "data_type": "string",
                        "required": True,
                        "value_type": "llm",
                        "description": "The order number the caller gave.",
                    },
                    {
                        "location": "header",
                        "name": "X-Api-Key",
                        "data_type": "string",
                        "required": True,
                        "value_type": "secret",
                        "secret_id": "YOUR_SECRET_ID",
                    },
                    {
                        "location": "header",
                        "name": "Accept",
                        "data_type": "string",
                        "required": False,
                        "value_type": "constant",
                        "constant_value": "application/json",
                    },
                ],
                "connection_id": "YOUR_AUTH_CONNECTION_ID",
            },
            idempotency_key="webhook-1",
        ),
        "POST",
        "/v1/tools/webhook",
        json={
            "name": "Order lookup",
            "description": "Finds an order by its number.",
            "webhook": {
                "target": {"url": "https://api.example.com/orders/{orderId}", "method": "GET", "timeoutMs": 10000},
                "parameters": [
                    {
                        "location": "path",
                        "name": "orderId",
                        "dataType": "string",
                        "required": True,
                        "valueType": "llm",
                        "description": "The order number the caller gave.",
                    },
                    {
                        "location": "header",
                        "name": "X-Api-Key",
                        "dataType": "string",
                        "required": True,
                        "valueType": "secret",
                        "secretId": "YOUR_SECRET_ID",
                    },
                    {
                        "location": "header",
                        "name": "Accept",
                        "dataType": "string",
                        "required": False,
                        "valueType": "constant",
                        "constantValue": "application/json",
                    },
                ],
                "connectionId": "YOUR_AUTH_CONNECTION_ID",
            },
        },
        result=types.Tool,
    ),
    Case(
        "tools.create_webhook minimal",
        lambda c: c.tools.create_webhook(
            name="Ping", webhook={"target": {"url": "https://api.example.com/ping", "method": "POST"}}
        ),
        "POST",
        "/v1/tools/webhook",
        json={"name": "Ping", "webhook": {"target": {"url": "https://api.example.com/ping", "method": "POST"}}},
        result=types.Tool,
    ),
    Case(
        "tools.create_openapi from a url",
        lambda c: c.tools.create_openapi(
            name="Orders API",
            url="https://api.example.com/openapi.json",
            base_url_override="https://api.example.com",
        ),
        "POST",
        "/v1/tools/openapi",
        json={
            "name": "Orders API",
            "url": "https://api.example.com/openapi.json",
            "baseUrlOverride": "https://api.example.com",
        },
        result=types.Tool,
    ),
    Case(
        "tools.create_openapi inline spec every field",
        lambda c: c.tools.create_openapi(
            name="Orders API",
            spec=OPENAPI_DOC,
            base_url_override="https://api.example.com",
            description="Orders and refunds",
            include_operations=["get_order"],
            auth_connection_id="YOUR_AUTH_CONNECTION_ID",
            operation_edits=[
                {
                    "name": "get_order",
                    "description": "Find an order by its number.",
                    "field_values": [
                        {
                            "target": "parameter",
                            "name": "region",
                            "location": "query",
                            "value_type": "constant",
                            "constant_value": "eu-west",
                        },
                        {"target": "parameter", "name": "X-Key", "value_type": "secret", "secret_id": "YOUR_SECRET_ID"},
                    ],
                    "auth": {"mode": "connection", "connection_id": "YOUR_AUTH_CONNECTION_ID"},
                },
                {"name": "list_orders", "auth": {"mode": "none"}},
            ],
            idempotency_key="openapi-1",
        ),
        "POST",
        "/v1/tools/openapi",
        json={
            "name": "Orders API",
            "spec": OPENAPI_DOC,  # the document is sent as given: its keys are data
            "baseUrlOverride": "https://api.example.com",
            "description": "Orders and refunds",
            "includeOperations": ["get_order"],
            "authConnectionId": "YOUR_AUTH_CONNECTION_ID",
            "operationEdits": [
                {
                    "name": "get_order",
                    "description": "Find an order by its number.",
                    "fieldValues": [
                        {
                            "target": "parameter",
                            "name": "region",
                            "location": "query",
                            "valueType": "constant",
                            "constantValue": "eu-west",
                        },
                        {"target": "parameter", "name": "X-Key", "valueType": "secret", "secretId": "YOUR_SECRET_ID"},
                    ],
                    "auth": {"mode": "connection", "connectionId": "YOUR_AUTH_CONNECTION_ID"},
                },
                {"name": "list_orders", "auth": {"mode": "none"}},
            ],
        },
        result=types.Tool,
    ),
    Case(
        "tools.preview_openapi from a url",
        lambda c: c.tools.preview_openapi(url="https://api.example.com/openapi.json"),
        "POST",
        "/v1/tools/openapi/preview",
        json={"url": "https://api.example.com/openapi.json"},
        result=types.OpenApiPreview,
    ),
    Case(
        "tools.preview_openapi inline spec",
        lambda c: c.tools.preview_openapi(spec=OPENAPI_DOC, base_url_override="https://api.example.com"),
        "POST",
        "/v1/tools/openapi/preview",
        json={"spec": OPENAPI_DOC, "baseUrlOverride": "https://api.example.com"},
        result=types.OpenApiPreview,
    ),
    Case(
        "secrets.list",
        lambda c: c.secrets.list(offset=20, limit=10),
        "GET",
        "/v1/secrets",
        query={"offset": "20", "limit": "10"},
        result=Page,
    ),
    Case("secrets.list defaults", lambda c: c.secrets.list(), "GET", "/v1/secrets", result=Page),
    Case(
        "auth_connections.list",
        lambda c: c.auth_connections.list(offset=20, limit=10),
        "GET",
        "/v1/auth-connections",
        query={"offset": "20", "limit": "10"},
        result=Page,
    ),
    Case(
        "auth_connections.list defaults",
        lambda c: c.auth_connections.list(),
        "GET",
        "/v1/auth-connections",
        result=Page,
    ),
    Case(
        "agents.workflow.get",
        lambda c: c.agents.workflow.get(AGENT_ID),
        "GET",
        f"/v1/agents/{AGENT_ID}/workflow",
        result=types.Workflow,
    ),
    Case(
        "agents.workflow.save_draft",
        lambda c: c.agents.workflow.save_draft(AGENT_ID, {"workflow": {"nodes": {}, "edges": {}}}, revision=3),
        "PUT",
        f"/v1/agents/{AGENT_ID}/workflow/draft",
        json={"document": '{"workflow":{"nodes":{},"edges":{}}}', "revision": 3},
        result=types.Workflow,
    ),
    # The document is user data: its snake_case keys, nulls and Arabic text reach the API as written.
    Case(
        "agents.workflow.save_draft keeps the document as written",
        lambda c: c.agents.workflow.save_draft(
            AGENT_ID, {"dynamic_variables": {"customer_name": "أحمد", "order_id": None}}, revision=0
        ),
        "PUT",
        f"/v1/agents/{AGENT_ID}/workflow/draft",
        json={"document": '{"dynamic_variables":{"customer_name":"أحمد","order_id":null}}', "revision": 0},
        result=types.Workflow,
    ),
    Case(
        "agents.workflow.publish",
        lambda c: c.agents.workflow.publish(AGENT_ID, revision=3),
        "POST",
        f"/v1/agents/{AGENT_ID}/workflow/publish",
        json={"revision": 3},
        result=types.WorkflowPublishResult,
    ),
    Case(
        "agents.workflow.discard",
        lambda c: c.agents.workflow.discard(AGENT_ID),
        "POST",
        f"/v1/agents/{AGENT_ID}/workflow/discard",
        result=types.Workflow,
    ),
    Case(
        "agents.workflow.remove",
        lambda c: c.agents.workflow.remove(AGENT_ID),
        "DELETE",
        f"/v1/agents/{AGENT_ID}/workflow",
        result=types.WorkflowRemoved,
    ),
    Case(
        "agents.client_tools.list",
        lambda c: c.agents.client_tools.list(AGENT_ID),
        "GET",
        f"/v1/agents/{AGENT_ID}/client-tools",
        result=list,
    ),
    Case(
        "agents.client_tools.create",
        lambda c: c.agents.client_tools.create(
            AGENT_ID,
            name="open_cart",
            description="Opens the cart screen in the app",
            parameters=[
                {"name": "cart_id", "type": "string", "required": True},
                {"name": "size", "type": "enum", "enum_values": ["small", "large"]},
                {"name": "customer_name", "type": "string", "value": "{{ customer_name }}"},
            ],
            expects_response=True,
            timeout_seconds=10,
            assignments=[{"path": "cart.total", "variable": "cart_total"}],
        ),
        "POST",
        f"/v1/agents/{AGENT_ID}/client-tools",
        json={
            "name": "open_cart",
            "description": "Opens the cart screen in the app",
            "parameters": [
                {"name": "cart_id", "type": "string", "required": True},
                {"name": "size", "type": "enum", "enumValues": ["small", "large"]},
                {"name": "customer_name", "type": "string", "value": "{{ customer_name }}"},
            ],
            "expectsResponse": True,
            "timeoutSeconds": 10,
            "assignments": [{"path": "cart.total", "variable": "cart_total"}],
        },
        result=list,
    ),
    Case(
        "agents.client_tools.create minimal",
        lambda c: c.agents.client_tools.create(AGENT_ID, name="close_cart", description="Closes it", parameters=[]),
        "POST",
        f"/v1/agents/{AGENT_ID}/client-tools",
        json={"name": "close_cart", "description": "Closes it", "parameters": []},
        result=list,
    ),
    Case(
        "agents.client_tools.update",
        lambda c: c.agents.client_tools.update(
            AGENT_ID, "open_cart", new_name="show_cart", expects_response=False, assignments=[]
        ),
        "PATCH",
        f"/v1/agents/{AGENT_ID}/client-tools/open_cart",
        json={"name": "show_cart", "expectsResponse": False, "assignments": []},
        result=list,
    ),
    Case(
        "agents.client_tools.update one field",
        lambda c: c.agents.client_tools.update(AGENT_ID, "open_cart", timeout_seconds=30),
        "PATCH",
        f"/v1/agents/{AGENT_ID}/client-tools/open_cart",
        json={"timeoutSeconds": 30},
        result=list,
    ),
    Case(
        "agents.client_tools.remove",
        lambda c: c.agents.client_tools.remove(AGENT_ID, "open_cart"),
        "DELETE",
        f"/v1/agents/{AGENT_ID}/client-tools/open_cart",
        result=list,
    ),
    Case(
        "agents.greeting_presets.list",
        lambda c: c.agents.greeting_presets.list(AGENT_ID),
        "GET",
        f"/v1/agents/{AGENT_ID}/greeting-presets",
        result=list,
    ),
    Case(
        "agents.greeting_presets.put",
        lambda c: c.agents.greeting_presets.put("agt_1", "returning", texts={"ar": "أهلا"}),
        "PUT",
        "/v1/agents/agt_1/greeting-presets/returning",
        json={"texts": {"ar": "أهلا"}},
        result=list,
    ),
    # texts is language -> text: its keys are data and reach the API as written.
    Case(
        "agents.greeting_presets.put keeps texts as written",
        lambda c: c.agents.greeting_presets.put(
            AGENT_ID, "vip", texts={"ar_eg": "أهلا {{ customer_name }}", "en": "Hi"}, is_default=True
        ),
        "PUT",
        f"/v1/agents/{AGENT_ID}/greeting-presets/vip",
        json={"texts": {"ar_eg": "أهلا {{ customer_name }}", "en": "Hi"}, "isDefault": True},
        result=list,
    ),
    Case(
        "agents.greeting_presets.remove",
        lambda c: c.agents.greeting_presets.remove(AGENT_ID, "returning"),
        "DELETE",
        f"/v1/agents/{AGENT_ID}/greeting-presets/returning",
        result=list,
    ),
    Case(
        "agents.variables.usage",
        lambda c: c.agents.variables.usage(AGENT_ID),
        "GET",
        f"/v1/agents/{AGENT_ID}/variable-usage",
        result=list,
    ),
    Case(
        "agents.variables.rename",
        lambda c: c.agents.variables.rename(AGENT_ID, "customer_name", to="caller_name"),
        "POST",
        f"/v1/agents/{AGENT_ID}/variables/customer_name/rename",
        json={"to": "caller_name"},
        result=types.Agent,
    ),
    Case(
        "agents.widget.get",
        lambda c: c.agents.widget.get(AGENT_ID),
        "GET",
        f"/v1/agents/{AGENT_ID}/widget",
        result=types.AgentWidgetSettings,
    ),
    Case(
        "agent_voices.list",
        lambda c: c.agent_voices.list(offset=20, limit=10, dialect="eg", gender="female", q="hu"),
        "GET",
        "/v1/agent-voices",
        query={"offset": "20", "limit": "10", "dialect": "eg", "gender": "female", "q": "hu"},
        result=Page,
    ),
    Case(
        "agent_voices.list dialect only",
        lambda c: c.agent_voices.list(dialect="eg"),
        "GET",
        "/v1/agent-voices",
        query={"dialect": "eg"},
        result=Page,
    ),
    Case("llm.models", lambda c: c.llm.models(), "GET", "/v1/llm/models", result=list),
    Case(
        "llm.estimate",
        lambda c: c.llm.estimate(model="gpt-4o"),
        "GET",
        "/v1/llm/estimate",
        query={"model": "gpt-4o"},
        result=types.LlmEstimate,
    ),
]


IDEMPOTENT_OPS = [
    (op.method, re.compile("^" + re.sub(r"\{\w+\}", "[^/]+", op.path) + "$")) for op in ops.ALL if op.idempotency_key
]


def sends_key(method: str, path: str) -> bool:
    return any(method == m and pattern.match(path) for m, pattern in IDEMPOTENT_OPS)


def check(case: Case, request: httpx.Request, result: Any, *, asynchronous: bool = False) -> None:
    assert request.method == case.method
    assert request.url.path == case.path
    assert dict(request.url.params) == case.query
    assert ("idempotency-key" in request.headers) is sends_key(case.method, case.path)
    content_type = request.headers.get("content-type", "")
    if case.json is not None:
        assert content_type == "application/json"
        assert json.loads(request.content) == case.json
    elif case.form is not None:
        assert content_type.startswith("multipart/form-data; boundary=")
        from _support import multipart_fields

        fields = multipart_fields(request)
        file = fields.pop("file")
        assert {k: v[2].decode() for k, v in fields.items()} == case.form
        assert all(filename is None for filename, _, _ in fields.values())
        assert (file[0], file[1]) == case.file
    else:
        assert request.content == b""
    if case.result is not None:
        expected = AsyncPage if asynchronous and case.result is Page else case.result  # await gives an AsyncPage
        assert isinstance(result, expected)


@pytest.mark.parametrize("case", CASES, ids=lambda c: c.name)
def test_sync_request_shape(case: Case) -> None:
    recorder = Recorder(respond)
    result = case.call(make_client(recorder))
    assert len(recorder.requests) == 1
    check(case, recorder.last, result)


@pytest.mark.parametrize("case", CASES, ids=lambda c: c.name)
def test_async_request_shape(case: Case) -> None:
    recorder = Recorder(respond)
    client = make_async_client(recorder)

    async def run() -> Any:
        result = case.call(client)
        return (await result) if inspect.isawaitable(result) else result

    result = asyncio.run(run())
    assert len(recorder.requests) == 1
    check(case, recorder.last, result, asynchronous=True)


def test_job_objects_are_accepted_wherever_an_id_is() -> None:
    recorder = Recorder(respond)
    client = make_client(recorder)
    initiated = client.text_to_speech.jobs.create("hi", voice_id="v1")
    job = client.text_to_speech.jobs.get(initiated)
    client.text_to_speech.jobs.get(job)
    assert [r.url.path for r in recorder.requests[1:]] == [f"/v1/text-to-speech/jobs/{JOB_ID}"] * 2


def test_path_parameters_are_escaped() -> None:
    recorder = Recorder(respond)
    make_client(recorder).text_to_speech.jobs.get("a/b?c")
    assert recorder.last.url.raw_path == b"/v1/text-to-speech/jobs/a%2Fb%3Fc"
    make_client(recorder).agents.sessions.end("../x", " s/1 ")
    assert recorder.last.url.raw_path == b"/v1/agents/..%2Fx/sessions/s%2F1/end"
    make_client(recorder).tools.get(" a/b c ")
    assert recorder.last.url.raw_path == b"/v1/tools/a%2Fb%20c"
    make_client(recorder).agents.tools.set_assignments("../x", "t/1", [])
    assert recorder.last.url.raw_path == b"/v1/agents/..%2Fx/tools/t%2F1/assignments"
    make_client(recorder).agents.client_tools.remove("../x", " a/b c ")
    assert recorder.last.url.raw_path == b"/v1/agents/..%2Fx/client-tools/a%2Fb%20c"
    make_client(recorder).agents.greeting_presets.put("agt_1", "a/b?c", texts={"en": "Hi"})
    assert recorder.last.url.raw_path == b"/v1/agents/agt_1/greeting-presets/a%2Fb%3Fc"
    make_client(recorder).agents.variables.rename("agt_1", "x/../y", to="z")
    assert recorder.last.url.raw_path == b"/v1/agents/agt_1/variables/x%2F..%2Fy/rename"


@pytest.mark.parametrize("value", [".", ".."])
@pytest.mark.parametrize(
    "call",
    [
        lambda c, v: c.text_to_speech.jobs.get(v),
        lambda c, v: c.speech_to_text.jobs.delete(v),
        lambda c, v: c.sound_cleaning.jobs.get(v),
        lambda c, v: c.widgets.create_ticket(v),
        lambda c, v: c.agents.sessions.get(AGENT_ID, v),
        lambda c, v: c.agents.sessions.end(v, JOB_ID),
        lambda c, v: c.tools.get(v),
        lambda c, v: c.agents.tools.set_assignments(AGENT_ID, v, []),
        lambda c, v: c.agents.client_tools.update(AGENT_ID, v, description="x"),
        lambda c, v: c.agents.greeting_presets.remove(AGENT_ID, v),
        lambda c, v: c.agents.variables.rename(AGENT_ID, v, to="z"),
    ],
)
def test_dot_segment_ids_are_refused_before_sending(call: Callable[[Any, str], Any], value: str) -> None:
    from echonova import UsageError

    recorder = Recorder(respond)
    with pytest.raises(UsageError, match="not a valid ID"):
        call(make_client(recorder), value)
    with pytest.raises(UsageError, match="not a valid ID"):
        asyncio.run(call(make_async_client(recorder), value))
    assert recorder.requests == []


@pytest.mark.parametrize(
    "call",
    [
        lambda c: c.agents.sessions.start(""),
        lambda c: c.agents.sessions.get(AGENT_ID, "  "),
        lambda c: c.agents.sessions.end(None, JOB_ID),
        lambda c: c.agents.get(""),
        lambda c: c.agents.update("  ", name="x"),
        lambda c: c.agents.archive(None),
        lambda c: c.tools.get(""),
        lambda c: c.agents.tools.set_assignments(AGENT_ID, "  ", []),
        lambda c: c.agents.client_tools.remove(AGENT_ID, ""),
        lambda c: c.agents.greeting_presets.put(AGENT_ID, " ", texts={"en": "Hi"}),
        lambda c: c.agents.variables.rename(AGENT_ID, None, to="z"),
    ],
)
def test_agent_and_session_ids_are_required(call: Callable[[Any], Any]) -> None:
    from echonova import UsageError

    recorder = Recorder(respond)
    with pytest.raises(UsageError):
        call(make_client(recorder))
    assert recorder.requests == []


def test_export_returns_raw_text_not_an_envelope() -> None:
    srt = make_client(respond).speech_to_text.jobs.export(JOB_ID, format="srt")
    assert srt.startswith("1\n00:00:00,000")
    export = make_client(respond).speech_to_text.jobs.export(JOB_ID, format="json")
    assert export.text == "hello"
    assert export.request_id == "r"


# --- Conformance with spec/mapping.json -----------------------------------------------------------


def mapped_operations() -> list[dict[str, Any]]:
    """The operations in spec/mapping.json, without the ones it excludes (with their reason)."""
    return [entry for entry in load_mapping()["operations"].values() if "excluded" not in entry]


def test_operations_match_the_mapping() -> None:
    registry = {op.name: op for op in ops.ALL}
    unpublished = [{**entry, "idempotency_key": False} for entry in load_mapping()["not_published_yet"].values()]
    expected = mapped_operations() + unpublished
    assert {entry["sdk"]["python"] for entry in expected} == set(registry)
    for entry in expected:
        op = registry[entry["sdk"]["python"]]
        assert (op.method, op.path) == (entry["method"], entry["path"])
        assert op.idempotency_key is entry["idempotency_key"], entry["sdk"]["python"]


def resolve_method(client: Any, dotted: str) -> Any:
    target = client
    for part in dotted.split("."):
        target = getattr(target, part)
    return target


@pytest.mark.parametrize("asynchronous", [False, True])
def test_every_mapped_parameter_is_accepted(asynchronous: bool) -> None:
    client = make_async_client(respond) if asynchronous else make_client(respond)
    for entry in mapped_operations():
        method = resolve_method(client, entry["sdk"]["python"])
        parameters = inspect.signature(method).parameters
        for param in entry["params"]:
            assert param["python"] in parameters, f"{entry['sdk']['python']} lacks {param['python']}"
