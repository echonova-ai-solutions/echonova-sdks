#!/usr/bin/env python3
"""Generate shared webhook-signature test vectors: spec/fixtures/webhooks/vectors.json.

Signatures are computed here with the standard library, following
spec/webhooks.json (Standard Webhooks v1), independently of any SDK code. Each
SDK's verify helper must accept every "valid" vector and reject every "invalid"
one with the stated reason. The secrets are made-up test values.
"""

from __future__ import annotations

import base64
import hashlib
import hmac
import json
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
OUT = ROOT / "spec" / "fixtures" / "webhooks" / "vectors.json"

# whsec_ followed by base64. These two are made-up values that happen to be valid base64.
SECRET = "whsec_TEST0000000000000000000000000000000000000000"
OTHER_SECRET = "whsec_TEST1111111111111111111111111111111111111111"
# Secrets created before the gateway switched to standard base64 used the URL-safe alphabet, unpadded.
URLSAFE_SECRET = "whsec_TEST" + "-_ab" * 9 + "cQ"  # made up; - and _ make it URL-safe, no padding
WEBHOOK_ID = "6b0400000000000000000001"
NOW = 1_762_300_800  # "now" for every vector; tests pass it explicitly


def key(secret: str) -> bytes:
    """The HMAC key: the base64 after whsec_, decoded (either alphabet, padding optional)."""
    text = secret.removeprefix("whsec_").replace("-", "+").replace("_", "/")
    return base64.b64decode(text + "=" * (-len(text) % 4), validate=True)


def sign(secret: str, webhook_id: str, timestamp: str, body: str) -> str:
    digest = hmac.new(key(secret), f"{webhook_id}.{timestamp}.{body}".encode("utf-8"), hashlib.sha256).digest()
    return "v1," + base64.b64encode(digest).decode()


def compact(payload: dict) -> str:
    # The gateway sends JSON.stringify(payload): compact separators, non-ASCII kept as-is.
    return json.dumps(payload, separators=(",", ":"), ensure_ascii=False)


def vector(name, event, payload, *, secret=SECRET, sign_with=None, timestamp=NOW, body=None, signature=None,
           webhook_id=WEBHOOK_ID, expect="valid", reason=None, expect_type=None, secrets=None,
           expect_transcript_ids=...):
    body = compact(payload) if body is None else body
    ts = str(timestamp)
    sig = signature if signature is not None else sign(sign_with or secret, webhook_id, ts, body)
    entry = {
        "name": name,
        "secrets": secrets or [secret],
        "now": NOW,
        "tolerance_seconds": 300,
        "headers": {"X-Webhook-Event": event, "webhook-id": webhook_id, "webhook-timestamp": ts,
                    "webhook-signature": sig},
        "body": body,
        "expect": expect,
    }
    if reason:
        entry["reason"] = reason
    if expect_type:
        entry["expect_type"] = expect_type
        entry["expect_webhook_id"] = webhook_id
    if expect_transcript_ids is not ...:
        entry["expect_transcript_ids"] = expect_transcript_ids  # ids of the parsed transcript; null when absent
    return entry


TTS_DONE = {
    "jobId": "000000000000000000000001",
    "apiKeyId": "000000000000000000000a01",
    "service": "tts",
    "durationSeconds": 3.4,
    "text": "مرحبا بكم في إيكونوڤا",
    "audioUrl": "https://storage.example.com/tts/out.wav?sig=redacted",
}
STT_DONE = {
    "jobId": "000000000000000000000002",
    "apiKeyId": "000000000000000000000a01",
    "service": "stt",
    "durationSeconds": 12.5,
    "transcription": "hello from the KYC team",
    "terminology": {"raw": "hello from the kyc team", "corrected": "hello from the KYC team", "edits": [],
                    "nearMisses": [], "warnings": [], "mapperStatus": "applied", "mapperVersion": "1"},
}
FAILED = {"jobId": "000000000000000000000003", "apiKeyId": "000000000000000000000a01", "service": "stt",
          "error": "Transcription failed. Try again."}
WARNING = {"apiKeyId": "000000000000000000000a01", "apiKeyName": "production", "creditsUsed": 8000,
           "creditLimit": 10000, "percentageUsed": 80}
EXHAUSTED = {"apiKeyId": "000000000000000000000a01", "apiKeyName": "production", "creditsUsed": 10000,
             "creditLimit": 10000}

# These events name themselves in the body, under type, and carry their fields in data.
SESSION = {"session_id": "000000000000000000000005", "agent_id": "000000000000000000000004"}
SESSION_ENDED = {"type": "session.ended", "timestamp": "2025-11-05T00:00:00.000Z",
                 "data": {**SESSION, "channel": "web_voice", "started_at": "2025-11-04T23:55:00.000Z",
                          "ended_at": "2025-11-05T00:00:00.000Z", "duration_seconds": 300,
                          "close_reason": "end_call", "recording_available": True}}
TRANSCRIPT_READY = {"type": "session.transcript_ready", "timestamp": "2025-11-05T00:00:05.000Z",
                    "data": {**SESSION, "channel": "web_voice",
                             "transcript_url": "https://api.example.com/v1/agents/a/conversations/s/transcript",
                             "recording_available": False}}
# Same items as GET /v1/agents/{agentId}/conversations/{sessionId}/transcript returns (Message). Present only when the
# transcript's JSON is at most 256 KiB.
TRANSCRIPT = [
    {"id": "000000000000000000000011", "direction": "inbound", "sender": "customer", "text": "hello",
     "createdAt": "2025-11-05T00:00:01.000Z", "type": "text"},
    {"id": "000000000000000000000012", "direction": "outbound", "sender": "bot", "text": "مرحبا",
     "createdAt": "2025-11-05T00:00:02.000Z", "type": "text", "latencyMs": 420},
]
TRANSCRIPT_READY_BODY = TRANSCRIPT_READY["data"]
TEST_EVENT = {"type": "webhook.test", "timestamp": "2025-11-05T00:00:00.000Z",
              "data": {"message": "This is a test event from EchoNova."}}

# Job and spending bodies also carry their event name under type (signed, unlike X-Webhook-Event). Older deliveries
# don't, so a body without it is checked by shape alone. Clean jobs carry no result field, so only the type tells a
# completed clean job from a failed one.
CLEAN_DONE = {"type": "job.completed", "jobId": "000000000000000000000006", "apiKeyId": "000000000000000000000a01",
              "service": "clean", "durationSeconds": 4.2}
CLEAN_FAILED = {"type": "job.failed", "jobId": "000000000000000000000006", "apiKeyId": "000000000000000000000a01",
                "service": "clean", "error": "Cleaning failed. Try again."}
MAX_SIGNATURES = 10  # v1 entries in webhook-signature; the gateway sends one per active secret


def other_signatures(count: int) -> str:
    """count well-formed v1 entries that match nothing (made-up bytes)."""
    return " ".join("v1," + base64.b64encode(bytes([i + 1]) * 32).decode() for i in range(count))


def main() -> None:
    signed = sign(SECRET, WEBHOOK_ID, str(NOW), compact(FAILED))
    vectors = [
        vector("tts job.completed", "job.completed", TTS_DONE, expect_type="JobCompleted"),
        vector("stt job.completed with terminology", "job.completed", STT_DONE, expect_type="JobCompleted"),
        vector("job.failed", "job.failed", FAILED, expect_type="JobFailed"),
        vector("spending.warning", "spending.warning", WARNING, expect_type="SpendingWarning"),
        vector("spending.exhausted", "spending.exhausted", EXHAUSTED, expect_type="SpendingExhausted"),
        vector("session.ended", "session.ended", SESSION_ENDED, expect_type="AgentSessionEnded"),
        vector("session.ended with a close reason from the future", "session.ended",
               {**SESSION_ENDED, "data": {**SESSION_ENDED["data"], "close_reason": "transferred", "channel": None}},
               expect_type="AgentSessionEnded"),
        vector("session.transcript_ready", "session.transcript_ready", TRANSCRIPT_READY,
               expect_type="AgentTranscriptReady", expect_transcript_ids=None),
        vector("session.transcript_ready with the transcript inside", "session.transcript_ready",
               {**TRANSCRIPT_READY, "data": {**TRANSCRIPT_READY_BODY, "transcript": TRANSCRIPT}},
               expect_type="AgentTranscriptReady", expect_transcript_ids=[m["id"] for m in TRANSCRIPT]),
        vector("session.transcript_ready with an empty transcript", "session.transcript_ready",
               {**TRANSCRIPT_READY, "data": {**TRANSCRIPT_READY_BODY, "transcript": []}},
               expect_type="AgentTranscriptReady", expect_transcript_ids=[]),
        # A transcript that is not a list is treated as absent; a bad item is skipped. Neither fails the delivery.
        vector("session.transcript_ready with a transcript that is not a list", "session.transcript_ready",
               {**TRANSCRIPT_READY, "data": {**TRANSCRIPT_READY_BODY, "transcript": "too large"}},
               expect_type="AgentTranscriptReady", expect_transcript_ids=None),
        vector("session.transcript_ready with a null transcript", "session.transcript_ready",
               {**TRANSCRIPT_READY, "data": {**TRANSCRIPT_READY_BODY, "transcript": None}},
               expect_type="AgentTranscriptReady", expect_transcript_ids=None),
        vector("session.transcript_ready with a bad item in the transcript", "session.transcript_ready",
               {**TRANSCRIPT_READY, "data": {**TRANSCRIPT_READY_BODY,
                                             "transcript": [TRANSCRIPT[0], "oops", {"text": "no id"}, 7,
                                                            {**TRANSCRIPT[1], "id": 12}]}},
               expect_type="AgentTranscriptReady", expect_transcript_ids=[TRANSCRIPT[0]["id"]]),
        vector("webhook.test", "webhook.test", TEST_EVENT, expect_type="WebhookTest"),
        vector("unknown event name parses", "agent.created", {"agentId": "000000000000000000000004"},
               expect_type="UnknownEvent"),
        vector("second secret in the list matches", "job.failed", FAILED, sign_with=OTHER_SECRET,
               secrets=[SECRET, OTHER_SECRET], expect_type="JobFailed"),
        # During a secret rotation the gateway signs with every active secret, space-separated.
        vector("one of several signatures matches (rotation)", "job.failed", FAILED,
               signature=sign(OTHER_SECRET, WEBHOOK_ID, str(NOW), compact(FAILED)) + " " + signed,
               expect_type="JobFailed"),
        vector("a signature of another version is ignored", "job.failed", FAILED,
               signature="v2,bm90IGEgcmVhbCBzaWduYXR1cmU= " + signed, expect_type="JobFailed"),
        vector("URL-safe secret from before the switch to base64", "job.failed", FAILED, secret=URLSAFE_SECRET,
               expect_type="JobFailed"),
        vector("secret without the whsec_ prefix", "job.failed", FAILED, secrets=[SECRET.removeprefix("whsec_")],
               expect_type="JobFailed"),
        vector("timestamp at the edge of tolerance", "job.failed", FAILED, timestamp=NOW - 300,
               expect_type="JobFailed"),
        vector("wrong secret", "job.failed", FAILED, sign_with=OTHER_SECRET, expect="invalid", reason="signature"),
        vector("tampered body", "job.failed", FAILED, body=compact({**FAILED, "error": None}), signature=signed,
               expect="invalid", reason="signature"),
        vector("re-serialised body (pretty-printed) does not match", "job.failed", FAILED,
               body=json.dumps(FAILED, indent=2, ensure_ascii=False), signature=signed, expect="invalid",
               reason="signature"),
        vector("a delivery replayed under another webhook-id", "job.failed", FAILED, signature=signed,
               webhook_id="6b0400000000000000000002", expect="invalid", reason="signature"),
        vector("signature without its v1, prefix", "job.failed", FAILED, signature=signed.removeprefix("v1,"),
               expect="invalid", reason="signature"),
        vector("hex signature of the old scheme", "job.failed", FAILED,
               signature=hmac.new(SECRET.encode(), f"{NOW}.{compact(FAILED)}".encode(), hashlib.sha256).hexdigest(),
               expect="invalid", reason="signature"),
        vector("stale timestamp", "job.failed", FAILED, timestamp=NOW - 301, expect="invalid", reason="timestamp"),
        vector("timestamp too far in the future", "job.failed", FAILED, timestamp=NOW + 301, expect="invalid",
               reason="timestamp"),
        vector("non-numeric timestamp", "job.failed", FAILED, timestamp="yesterday", expect="invalid",
               reason="timestamp"),
        # X-Webhook-Event is not covered by the signature, so a captured delivery can be replayed under another
        # event name. A completed job must carry its result, which a failed job's body never has.
        vector("stt job.failed body sent as job.completed", "job.completed", FAILED, expect="invalid",
               reason="payload"),
        vector("tts job.failed body sent as job.completed", "job.completed", {**FAILED, "service": "tts"},
               expect="invalid", reason="payload"),
        # The other relabellings: a failed job carries no result, and a spending event carries its credits.
        vector("tts job.completed body sent as job.failed", "job.failed", TTS_DONE, expect="invalid",
               reason="payload"),
        vector("stt job.completed body sent as job.failed", "job.failed", STT_DONE, expect="invalid",
               reason="payload"),
        vector("job.failed body sent as spending.exhausted", "spending.exhausted", FAILED, expect="invalid",
               reason="payload"),
        vector("tts job.completed body sent as spending.warning", "spending.warning", TTS_DONE, expect="invalid",
               reason="payload"),
        vector("job.failed with a null result still parses", "job.failed", {**FAILED, "audioUrl": None},
               expect_type="JobFailed"),
        vector("session.transcript_ready body sent as session.ended", "session.ended", TRANSCRIPT_READY,
               expect="invalid", reason="payload"),
        vector("session.ended without its data", "session.ended", {"type": "session.ended"}, expect="invalid",
               reason="payload"),
        vector("job.failed body sent as webhook.test", "webhook.test", FAILED, expect="invalid", reason="payload"),
        # The event name in the body is signed: when it is there, it must be the event the delivery is sent as.
        vector("tts job.completed with its type in the body", "job.completed", {"type": "job.completed", **TTS_DONE},
               expect_type="JobCompleted"),
        # The transcript of a file without speech is empty.
        vector("stt job.completed of a silent file", "job.completed",
               {"type": "job.completed", **STT_DONE, "transcription": ""}, expect_type="JobCompleted"),
        vector("stt job.completed with its type but no transcription", "job.completed",
               {"type": "job.completed", **{k: v for k, v in STT_DONE.items() if k != "transcription"}},
               expect_type="JobCompleted"),
        vector("stt job.completed of a silent file without a type", "job.completed",
               {**STT_DONE, "transcription": ""}, expect_type="JobCompleted"),
        vector("stt job.completed without a transcription or a type", "job.completed",
               {k: v for k, v in STT_DONE.items() if k != "transcription"}, expect="invalid", reason="payload"),
        vector("job.failed with its type in the body", "job.failed", {"type": "job.failed", **FAILED},
               expect_type="JobFailed"),
        vector("clean job.completed with its type in the body", "job.completed", CLEAN_DONE,
               expect_type="JobCompleted"),
        vector("clean job.failed with its type in the body", "job.failed", CLEAN_FAILED, expect_type="JobFailed"),
        vector("spending.warning with its type in the body", "spending.warning",
               {"type": "spending.warning", **WARNING}, expect_type="SpendingWarning"),
        vector("spending.exhausted with its type in the body", "spending.exhausted",
               {"type": "spending.exhausted", **EXHAUSTED}, expect_type="SpendingExhausted"),
        vector("clean job.completed body sent as job.failed", "job.failed", CLEAN_DONE, expect="invalid",
               reason="payload"),
        vector("clean job.failed body sent as job.completed", "job.completed", CLEAN_FAILED, expect="invalid",
               reason="payload"),
        vector("tts body typed job.failed sent as job.completed", "job.completed",
               {**FAILED, "type": "job.failed", "service": "tts", "audioUrl": "https://storage.example.com/x.wav"},
               expect="invalid", reason="payload"),
        vector("typed spending.warning body sent as spending.exhausted", "spending.exhausted",
               {"type": "spending.warning", **WARNING}, expect="invalid", reason="payload"),
        vector("typed spending.exhausted body sent as spending.warning", "spending.warning",
               {"type": "spending.exhausted", **EXHAUSTED}, expect="invalid", reason="payload"),
        vector("spending-shaped body typed job.failed sent as spending.exhausted", "spending.exhausted",
               {"type": "job.failed", **WARNING}, expect="invalid", reason="payload"),
        # Without a type (deliveries from before the API signed the event name) only the shape is checked.
        vector("spending.exhausted body without a type still parses", "spending.exhausted", EXHAUSTED,
               expect_type="SpendingExhausted"),
        vector("clean job.completed body without a type still parses", "job.completed",
               {k: v for k, v in CLEAN_DONE.items() if k != "type"}, expect_type="JobCompleted"),
        # Without a type, a completed job never has an error key and a failed job never has a duration.
        vector("clean job.failed body without a type sent as job.completed", "job.completed",
               {k: v for k, v in CLEAN_FAILED.items() if k != "type"}, expect="invalid", reason="payload"),
        vector("clean job.failed body with a null error and no type sent as job.completed", "job.completed",
               {**{k: v for k, v in CLEAN_FAILED.items() if k != "type"}, "error": None}, expect="invalid",
               reason="payload"),
        vector("clean job.completed body without a type sent as job.failed", "job.failed",
               {k: v for k, v in CLEAN_DONE.items() if k != "type"}, expect="invalid", reason="payload"),
        vector("clean job.completed body with a null duration and no type sent as job.failed", "job.failed",
               {**{k: v for k, v in CLEAN_DONE.items() if k != "type"}, "durationSeconds": None}, expect="invalid",
               reason="payload"),
        # A type in the body must equal the event name for every event, known or not.
        vector("typed body sent under a misspelled event name", "Job.Completed", CLEAN_DONE, expect="invalid",
               reason="payload"),
        vector("typed body sent under an unknown event name", "job.created", CLEAN_DONE, expect="invalid",
               reason="payload"),
        vector("unknown event that names itself in the body parses", "agent.created",
               {"type": "agent.created", "agentId": "000000000000000000000004"}, expect_type="UnknownEvent"),
        vector("unknown event with a type that is not a string parses", "agent.created",
               {"type": 5, "agentId": "000000000000000000000004"}, expect_type="UnknownEvent"),
        # The gateway sends one v1 entry per active secret. More than 10 is refused before any HMAC is computed.
        vector("10 signatures, the last one matches", "job.failed", FAILED,
               signature=other_signatures(MAX_SIGNATURES - 1) + " " + signed, expect_type="JobFailed"),
        vector("11 signatures are refused even when one matches", "job.failed", FAILED,
               signature=other_signatures(MAX_SIGNATURES) + " " + signed, expect="invalid", reason="signature"),
        vector("entries of other versions do not count towards the 10", "job.failed", FAILED,
               signature="v2,bm90IGEgcmVhbCBzaWduYXR1cmU= " * 5 + other_signatures(MAX_SIGNATURES - 1) + " " + signed,
               expect_type="JobFailed"),
        # Seconds since the epoch never need more than 15 digits; a longer value is refused before it is parsed.
        vector("timestamp with thousands of leading zeros", "job.failed", FAILED, timestamp="0" * 4990 + str(NOW),
               expect="invalid", reason="timestamp"),
    ]
    for header in ("webhook-signature", "webhook-id", "webhook-timestamp", "X-Webhook-Event"):
        missing = vector(f"missing {header} header", "job.failed", FAILED, expect="invalid", reason="headers")
        del missing["headers"][header]
        vectors.append(missing)
    old_scheme = vector("only the old X-Webhook-Timestamp and X-Webhook-Signature headers", "job.failed", FAILED,
                        expect="invalid", reason="headers")
    old_scheme["headers"] = {"X-Webhook-Event": "job.failed", "X-Webhook-Timestamp": str(NOW),
                             "X-Webhook-Signature": old_scheme["headers"]["webhook-signature"]}
    vectors.append(old_scheme)

    OUT.parent.mkdir(parents=True, exist_ok=True)
    OUT.write_text(json.dumps({"source": "tools/build_webhook_vectors.py", "vectors": vectors}, indent=2,
                              ensure_ascii=False) + "\n", encoding="utf-8")
    print(f"wrote {OUT.relative_to(ROOT)}: {len(vectors)} vectors")


if __name__ == "__main__":
    main()
