"""Request parameter types. Plain dicts with these keys type-check."""

from __future__ import annotations

from collections.abc import Mapping, Sequence
from typing import Literal, NotRequired

from typing_extensions import TypedDict

from .._config import Timeout

__all__ = [
    "CleanOptions",
    "ClientTool",
    "ClientToolParameter",
    "FirstMessage",
    "Keyword",
    "RequestOptions",
    "Terminology",
    "VariableValue",
    "WidgetUser",
]

VariableValue = str | int | float | bool
"""A value for one of the agent's ``{{ variables }}``."""


class Keyword(TypedDict):
    """One terminology entry with options. A plain string is a keyword with no options.

    Terms are written exactly as typed.
    """

    term: str
    variants: NotRequired[Sequence[str]]
    blocked: NotRequired[Sequence[str]]
    context_words: NotRequired[Sequence[str]]
    needs_context: NotRequired[bool]


class Terminology(TypedDict):
    """Terms the transcript should spell your way. Send the full list with every request."""

    keywords: Sequence[str | Keyword]


class CleanOptions(TypedDict, total=False):
    """Sound Cleaning settings, as keyword arguments of ``sound_cleaning.clean()``."""

    cutoff_freq: float
    q_factor: float
    target_lufs: float
    true_peak_dbfs: float
    comp_thresh_db: float
    comp_ratio: float
    comp_attack_ms: float
    comp_release_ms: float
    sample_rate: int
    bit_depth: int


class WidgetUser(TypedDict, total=False):
    """The visitor a widget ticket is for."""

    id: str
    name: str


class FirstMessage(TypedDict):
    """How the agent opens a session.

    ``{"type": "text", "text": "..."}`` says your line, with ``{{ variables }}`` filled in.
    ``{"type": "preset", "key": "..."}`` uses one of the agent's saved openings.
    ``{"type": "none"}`` waits for the caller to speak first.
    """

    type: Literal["text", "preset", "none"]
    text: NotRequired[str]
    key: NotRequired[str]


class ClientToolParameter(TypedDict):
    """One argument of a ``ClientTool``. ``value`` fixes it: the model then never chooses it.

    The app receives it with the other arguments, so don't put anything private in it.
    """

    name: str
    type: Literal["string", "number", "boolean", "enum"]
    description: NotRequired[str]
    required: NotRequired[bool]
    enum_values: NotRequired[Sequence[str]]
    value: NotRequired[str]


class ClientTool(TypedDict):
    """A tool the app that joins the session runs when the agent calls it.

    With ``expects_response`` False the agent goes on at once. ``timeout_seconds`` is how
    long it waits for an answer otherwise (1 to 60, 10 by default).
    """

    name: str
    description: str
    parameters: NotRequired[Sequence[ClientToolParameter]]
    expects_response: NotRequired[bool]
    timeout_seconds: NotRequired[int]


class RequestOptions(TypedDict, total=False):
    """Per-call overrides accepted by every API method."""

    timeout: float | Timeout
    max_retries: int
    deadline: float
    extra_headers: Mapping[str, str]
