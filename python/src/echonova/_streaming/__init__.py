"""Streaming: WebSocket protocols for Text to Speech and Speech to Text.

The client exposes these through ``client.text_to_speech.connect()`` /
``speak()``, ``client.speech_to_text.connect()`` / ``transcribe_stream()`` and
``client.speech_to_text.connect_live()`` / ``transcribe_live()``.
"""

from ._api import (
    AsyncConnecting,
    connect_stt,
    connect_stt_live,
    connect_stt_live_sync,
    connect_stt_sync,
    connect_tts,
    connect_tts_sync,
    speak,
    speak_sync,
)
from ._options import ReconnectPolicy, StreamOptions
from ._stt_session import AsyncSttLiveSession, AsyncSttSession, SttLiveSession, SttSession
from ._transcribe import transcribe_live, transcribe_live_sync, transcribe_stream, transcribe_stream_sync
from ._tts_session import AsyncSynthesis, AsyncTtsSession, Synthesis, TtsSession
from ._types import (
    AudioDropped,
    ChargeState,
    LiveTranscribeEvent,
    PartialTranscript,
    Reconnected,
    SegmentMark,
    SessionEnded,
    SessionSaved,
    SessionSummary,
    StreamErrorEvent,
    SttEvent,
    SttLiveEvent,
    SynthesisMetrics,
    SynthesisOutcome,
    SynthesisResult,
    SynthesisState,
    TerminologySet,
    TranscribeEvent,
    Transcript,
    UnknownEvent,
)

__all__ = [
    "AsyncConnecting",
    "AsyncSttLiveSession",
    "AsyncSttSession",
    "AsyncSynthesis",
    "AsyncTtsSession",
    "AudioDropped",
    "ChargeState",
    "LiveTranscribeEvent",
    "PartialTranscript",
    "ReconnectPolicy",
    "Reconnected",
    "SegmentMark",
    "SessionEnded",
    "SessionSaved",
    "SessionSummary",
    "StreamErrorEvent",
    "StreamOptions",
    "SttEvent",
    "SttLiveEvent",
    "SttLiveSession",
    "SttSession",
    "Synthesis",
    "SynthesisMetrics",
    "SynthesisOutcome",
    "SynthesisResult",
    "SynthesisState",
    "TerminologySet",
    "TranscribeEvent",
    "Transcript",
    "TtsSession",
    "UnknownEvent",
    "connect_stt",
    "connect_stt_live",
    "connect_stt_live_sync",
    "connect_stt_sync",
    "connect_tts",
    "connect_tts_sync",
    "speak",
    "speak_sync",
    "transcribe_live",
    "transcribe_live_sync",
    "transcribe_stream",
    "transcribe_stream_sync",
]
