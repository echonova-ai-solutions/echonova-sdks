"""The live Speech to Text stream: transcript.partial parsing, LivePlan, the live session and transcribe_live.

Session and helper tests run async and sync.
"""

from __future__ import annotations

import asyncio
import time
from collections.abc import AsyncIterator, Iterator
from typing import Any

import pytest
from mock_server import MockServer, SttAction
from stream_adapters import Bridge, open_stt_live, run_transcribe
from stream_helpers import TEST_KEY, options_for, pcm, run

from echonova import AsyncEchoNova, EchoNova, InsufficientBalanceError
from echonova._streaming import (
    AsyncSttLiveSession,
    PartialTranscript,
    Reconnected,
    ReconnectPolicy,
    SegmentMark,
    SessionSaved,
    SttLiveSession,
    Transcript,
)
from echonova._streaming._stt_protocol import LIVE_REPLAY_SECONDS, LivePlan, SttProtocol
from echonova.types.streaming import LiveTranscribeEvent, SttLiveEvent

FAST = ReconnectPolicy(max_attempts=3, initial_delay=0.01)
SENTENCE = 32_000  # bytes in one 1-second sentence at 16 kHz


@pytest.fixture(autouse=True)
def one_second_sentences(server: MockServer) -> None:
    server.stt.auto_cut_seconds = 1.0  # the mock's stand-in for a pause after each second of speech


def source(mode: str, data: bytes, chunk: int = 3_200, delay: float = 0.0) -> Any:
    pieces = [data[i : i + chunk] for i in range(0, len(data), chunk)]
    if mode == "async":

        async def agen() -> AsyncIterator[bytes]:
            for piece in pieces:
                if delay:
                    await asyncio.sleep(delay)
                yield piece

        return agen()

    def gen() -> Iterator[bytes]:
        for piece in pieces:
            if delay:
                time.sleep(delay)
            yield piece

    return gen()


def transcripts(events: list[Any]) -> list[Transcript]:
    return [e for e in events if isinstance(e, Transcript)]


def partials(events: list[Any]) -> list[PartialTranscript]:
    return [e for e in events if isinstance(e, PartialTranscript)]


def wait_for(predicate: Any, timeout: float = 5.0) -> None:
    deadline = time.monotonic() + timeout
    while not predicate():
        if time.monotonic() > deadline:
            raise AssertionError("condition not met in time")
        time.sleep(0.01)


# --- Protocol -------------------------------------------------------------------------------------

STARTED = {
    "type": "session.started",
    "sessionId": "s1",
    "language": "ar",
    "sampleRate": 16000,
    "maxSessionSeconds": 1500,
    "jobId": "job-1",
    "mode": "live",
}


def started() -> SttProtocol:
    p = SttProtocol(16_000)
    p.receive_event(STARTED, 5.0)
    return p


def test_partial_is_parsed() -> None:
    p = started()
    frame = {
        "type": "transcript.partial",
        "confirmed": "متى",
        "tentative": "الاجتماع",
        "language": "ar",
        "audioSeconds": 1.5,
    }
    p.receive_event(frame, 6.0)
    (event,) = p.events
    assert event == PartialTranscript("متى", "الاجتماع", "ar", 1.5)
    assert event.raw == frame
    assert p.mode == "live"


def test_partial_fields_are_lenient() -> None:
    p = started()
    p.receive_event({"type": "transcript.partial", "tentative": "hi", "audioSeconds": 2}, 6.0)  # no language yet
    p.receive_event({"type": "transcript.partial", "confirmed": "hi", "tentative": "", "audioSeconds": "x"}, 6.1)
    assert list(p.events) == [PartialTranscript("", "hi", None, 2.0), PartialTranscript("hi", "", None, 0.0)]


@pytest.mark.parametrize(
    "frame",
    [
        {"type": "transcript.partial"},
        {"type": "transcript.partial", "confirmed": None, "tentative": None, "audioSeconds": 1},
        {"type": "transcript.partial", "confirmed": ["x"], "tentative": 5},
    ],
)
def test_a_malformed_partial_is_ignored(frame: dict[str, Any]) -> None:
    p = started()
    p.receive_event(frame, 6.0)
    assert list(p.events) == []
    assert p.fatal is None
    assert p.state == "open"


def test_the_segment_stream_has_no_mode() -> None:
    p = SttProtocol(16_000)
    p.receive_event({k: v for k, v in STARTED.items() if k != "mode"}, 5.0)
    assert p.mode is None


# --- LivePlan -------------------------------------------------------------------------------------


def test_live_plan_never_cuts_and_keeps_samples_whole() -> None:
    plan = LivePlan(16_000)
    pieces = plan.split(b"\x01\x02\x03")
    assert [(p.data, p.cut) for p in pieces] == [(b"\x01\x02", False)]
    assert [(p.data, p.cut) for p in plan.split(b"\x04")] == [(b"\x03\x04", False)]
    assert plan.split(b"\x05") == []
    assert plan.finish() == 1


def test_live_plan_replays_audio_since_the_last_transcript() -> None:
    plan = LivePlan(16_000)
    plan.delivered(b"a" * 100)
    plan.result()  # a transcript: that audio is done with
    plan.delivered(b"b" * 50)
    plan.partial(PartialTranscript("", "w1"))
    assert plan.replay() == b"b" * 50
    assert not plan.tail_answered  # a sentence is in progress
    plan.failed()  # the sentence failed: nothing in progress, but its audio stays for a replay
    assert plan.tail_answered
    assert plan.replay() == b"b" * 50
    plan.handed_over()
    assert plan.replay() == b""
    assert plan.take_dropped() == ()


def test_live_plan_caps_the_replay_and_reports_trimmed_speech() -> None:
    plan = LivePlan(1_000)
    limit = int(1_000 * LIVE_REPLAY_SECONDS) * 2
    plan.delivered(b"s" * limit)
    plan.delivered(b"t" * 2_000)  # one second over, during silence: nothing to report
    assert len(plan.replay()) == limit
    assert plan.take_dropped() == ()
    plan.partial(PartialTranscript("", ""))  # an empty partial is not speech
    plan.delivered(b"u" * 2_000)
    assert plan.take_dropped() == ()
    plan.partial(PartialTranscript("w1", "w2"))
    plan.delivered(b"v" * 4_000)  # two seconds of speech trimmed
    assert plan.replay().endswith(b"v" * 4_000)
    assert len(plan.replay()) == limit
    (mark,) = plan.take_dropped()
    assert mark == SegmentMark(index=0, audio_offset_s=4.0, duration_s=2.0, expect_result=True)
    assert plan.take_dropped() == ()  # reported once


def test_live_plan_keeps_the_sentence_across_a_new_session() -> None:
    plan = LivePlan(16_000)
    plan.partial(PartialTranscript("w1", ""))
    plan.new_session()
    assert not plan.tail_answered


def test_live_plan_forgets_speech_trimmed_before_a_transcript() -> None:
    plan = LivePlan(8_000)
    second = 8_000 * 2
    plan.delivered(bytes(25 * second))  # silence
    plan.partial(PartialTranscript("w1", ""))
    plan.delivered(bytes(8 * second))  # about 3 s trimmed mid-sentence
    plan.result()
    assert plan.take_dropped() == ()


# --- Session --------------------------------------------------------------------------------------


def test_live_session_streams_partials_and_sentences(
    server: MockServer, opts: Any, mode: str, bridge: Bridge | None
) -> None:
    stt = open_stt_live(mode, opts, bridge, sample_rate=16_000, language="ar")
    assert stt.session_id == server.stt_conns[0].session_id
    stt.send_audio(pcm(2.2))
    summary = stt.stop()
    events, error = stt.events()
    assert error is None
    conn = server.stt_conns[0]
    assert conn.live
    assert server.attempts[0].path.startswith("/v1/speech-to-text/stream/live?")
    assert conn.query == {"sample_rate": "16000", "language": "ar", "encoding": "pcm_s16le"}
    assert [t.text for t in transcripts(events)] == ["sentence 1", "sentence 2", "sentence 3"]
    assert partials(events)[0] == PartialTranscript("", "w1", "ar", 0.5)
    assert partials(events)[1] == PartialTranscript("w1", "w2", "ar", 1.0)
    first_transcript = events.index(transcripts(events)[0])
    assert all(isinstance(e, PartialTranscript) for e in events[:first_transcript])
    assert summary.reason == "stopped"
    assert summary.job_id == conn.job_id


def test_finish_sentence_sends_end_segment(server: MockServer, opts: Any, mode: str, bridge: Bridge | None) -> None:
    server.stt.auto_cut_seconds = 60.0  # no pause: only finish_sentence() ends the sentence
    stt = open_stt_live(mode, opts, bridge, sample_rate=16_000)
    stt.send_audio(pcm(0.6))
    assert stt.finish_sentence() is None
    stt.send_audio(pcm(0.3))
    stt.stop()
    events, error = stt.events()
    assert error is None
    assert server.stt_conns[0].received == [{"type": "end_segment"}, {"type": "stop"}]
    assert [round(t.duration_seconds, 3) for t in transcripts(events)] == [0.6, 0.3]


def test_live_sessions_have_no_terminology_or_segments() -> None:
    for cls in (SttLiveSession, AsyncSttLiveSession):
        assert not hasattr(cls, "set_terminology")
        assert not hasattr(cls, "end_segment")
        assert hasattr(cls, "finish_sentence")


def test_a_malformed_partial_on_the_wire_is_skipped(
    server: MockServer, opts: Any, mode: str, bridge: Bridge | None
) -> None:
    server.stt.live_raw_partials = [
        {"type": "transcript.partial"},
        {"type": "transcript.partial", "confirmed": 1, "tentative": [], "audioSeconds": "soon"},
    ]
    stt = open_stt_live(mode, opts, bridge, sample_rate=16_000)
    stt.send_audio(pcm(1.0))
    stt.stop()
    events, error = stt.events()
    assert error is None
    assert [t.text for t in transcripts(events)] == ["sentence 1"]
    assert all(e.confirmed or e.tentative for e in partials(events))


# --- transcribe_live ------------------------------------------------------------------------------


def test_transcribe_live_yields_partials_and_sentences(server: MockServer, mode: str) -> None:
    audio = pcm(2.5)
    events, error = run_transcribe(
        mode, options_for(server), source(mode, audio), live=True, sample_rate=16_000, language="ar"
    )
    assert error is None
    assert [t.text for t in transcripts(events)] == ["sentence 1", "sentence 2", "sentence 3"]
    assert [t.index for t in transcripts(events)] == [0, 1, 2]
    assert len(partials(events)) >= 4
    conn = server.stt_conns[0]
    assert conn.live
    assert bytes(conn.audio) == audio
    assert conn.received == [{"type": "stop"}]  # nothing cut by the SDK, no terminology
    assert events[-1] == SessionSaved(conn.job_id, "saved", conn.session_id)


def test_transcribe_live_without_partials(server: MockServer, mode: str) -> None:
    events, error = run_transcribe(
        mode, options_for(server), source(mode, pcm(2.5)), live=True, sample_rate=16_000, partials=False
    )
    assert error is None
    assert partials(events) == []
    assert [type(e).__name__ for e in events] == ["Transcript"] * 3 + ["SessionSaved"]
    assert server.stt_conns[0].query == {"sample_rate": "16000", "encoding": "pcm_s16le"}


def test_transcribe_live_replays_audio_since_the_last_sentence(server: MockServer, mode: str) -> None:
    server.stt.actions.append(SttAction("abort", after_bytes=SENTENCE + 16_000))  # half-way through sentence 2
    audio = pcm(3.0)
    events, error = run_transcribe(
        mode,
        options_for(server),
        source(mode, audio, delay=0.005),
        live=True,
        sample_rate=16_000,
        language="ar",
        reconnect=FAST,
    )
    assert error is None
    reconnects = [e for e in events if isinstance(e, Reconnected)]
    assert [(r.reason, r.attempt) for r in reconnects] == [("connection_lost", 1)]
    assert transcripts(events)[0].text == "sentence 1"
    _, second = server.stt_conns
    assert second.live
    replayed_from = len(audio) - len(second.audio)
    assert audio.endswith(bytes(second.audio))
    # Replayed from the end of sentence 1 (give or take the transcript's trip), never sentence 1 again.
    assert SENTENCE <= replayed_from < SENTENCE + 16_000
    assert [t.index for t in transcripts(events)] == list(range(len(transcripts(events))))


def test_transcribe_live_rolls_over_before_the_session_limit(server: MockServer, mode: str) -> None:
    server.stt.max_session_seconds = 2
    options = options_for(server, rollover_margin=1.6, max_connect_attempts=1_000)
    audio = pcm(2.0)
    events, error = run_transcribe(
        mode, options, source(mode, audio, delay=0.04), live=True, sample_rate=16_000, language="ar", reconnect=FAST
    )
    assert error is None
    rollovers = [e for e in events if isinstance(e, Reconnected)]
    assert rollovers
    assert all(r.reason == "rollover" for r in rollovers)
    assert len(server.stt_conns) == len(rollovers) + 1
    assert b"".join(bytes(c.audio) for c in server.stt_conns) == audio  # nothing lost, nothing sent twice
    wait_for(lambda: all(conn.close_code is not None for conn in server.stt_conns))
    for conn in server.stt_conns:
        assert conn.live
        assert conn.received[-1] == {"type": "stop"}
        assert conn.close_code == 1000
    assert sum(t.duration_seconds for t in transcripts(events)) == pytest.approx(2.0)
    saved = [e for e in events if isinstance(e, SessionSaved)]
    assert [(e.job_id, e.session_id) for e in saved] == [(c.job_id, c.session_id) for c in server.stt_conns]


def test_transcribe_live_after_the_server_max_duration(server: MockServer, mode: str) -> None:
    server.stt.enforce_max_duration = 0.25
    audio = pcm(1.0)
    events, error = run_transcribe(
        mode,
        options_for(server),
        source(mode, audio, delay=0.05),
        live=True,
        sample_rate=16_000,
        reconnect=ReconnectPolicy(max_attempts=0, initial_delay=0.01),
    )
    assert error is None
    reasons = [e.reason for e in events if isinstance(e, Reconnected)]
    assert reasons
    assert set(reasons) == {"max_duration"}
    assert bytes(server.stt_conns[-1].audio).endswith(audio[-3_200:])  # the open sentence is sent again


def test_transcribe_live_never_reconnects_after_a_billing_close(server: MockServer, mode: str) -> None:
    server.stt.fail_after_segments = (1, "insufficient_balance")
    events, error = run_transcribe(
        mode,
        options_for(server),
        source(mode, pcm(3.0), delay=0.005),
        live=True,
        sample_rate=16_000,
        reconnect=FAST,
    )
    assert isinstance(error, InsufficientBalanceError)
    assert [t.text for t in transcripts(events)] == ["sentence 1"]
    assert len(server.stt_conns) == 1


def test_sync_and_async_yield_the_same_live_events(server: MockServer) -> None:
    audio = pcm(2.5)
    outputs = []
    for mode in ("async", "sync"):
        events, error = run_transcribe(mode, options_for(server), source(mode, audio), live=True, sample_rate=16_000)
        assert error is None
        outputs.append([(type(e).__name__, getattr(e, "text", None), getattr(e, "tentative", None)) for e in events])
    assert outputs[0] == outputs[1]


# --- Client wiring --------------------------------------------------------------------------------


def _http_base(server: MockServer) -> str:
    return server.url.replace("ws://", "http://", 1)


def test_sync_client_live_stream(server: MockServer) -> None:
    with EchoNova(api_key=TEST_KEY, base_url=_http_base(server)) as client:
        with client.speech_to_text.connect_live(sample_rate=16_000, language="en") as stt:
            stt.send_audio(pcm(1.2))
            stt.finish_sentence()
            stt.stop()
            session_events: list[SttLiveEvent] = list(stt)
        helper_events: list[LiveTranscribeEvent] = list(
            client.speech_to_text.transcribe_live(pcm(1.0), sample_rate=16_000, partials=False)
        )
    assert [a.path.split("?")[0] for a in server.attempts] == ["/v1/speech-to-text/stream/live"] * 2
    assert server.attempts[0].headers["Authorization"] == f"Bearer {TEST_KEY}"
    assert any(isinstance(e, PartialTranscript) for e in session_events)
    assert [type(e).__name__ for e in helper_events] == ["Transcript", "SessionSaved"]


def test_async_client_live_stream(server: MockServer) -> None:
    async def body() -> tuple[list[object], list[object]]:
        async with AsyncEchoNova(api_key=TEST_KEY, base_url=_http_base(server)) as client:
            async with client.speech_to_text.connect_live(sample_rate=16_000) as stt:
                await stt.send_audio(pcm(1.0))
                await stt.stop()
                session_events = [event async for event in stt]
            helper_events = [
                event async for event in client.speech_to_text.transcribe_live(pcm(1.0), sample_rate=16_000)
            ]
            return session_events, helper_events

    session_events, helper_events = run(body())
    assert all(a.path.startswith("/v1/speech-to-text/stream/live") for a in server.attempts)
    assert any(isinstance(e, Transcript) for e in session_events)
    assert any(isinstance(e, PartialTranscript) for e in helper_events)
