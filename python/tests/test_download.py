"""Signed-link downloads: no credentials, streamed to disk or returned, expired links explained."""

from __future__ import annotations

import asyncio
import logging
from collections.abc import Iterator
from pathlib import Path
from typing import Any

import httpx
import pytest

from _support import JOB_ID, SIGNED_URL, TEST_KEY, FakeTime, Recorder, make_async_client, make_client, ok
from echonova import (
    APITimeoutError,
    DownloadExpiredError,
    JobFailedError,
    NotFoundError,
    ProtocolError,
    ServerError,
    UsageError,
)

AUDIO = b"RIFF" + b"\x01" * 200_000


def storage(*responses: httpx.Response) -> Recorder:
    pending = list(responses)
    return Recorder(lambda r: pending.pop(0) if pending else httpx.Response(200, content=AUDIO))


def api(request: httpx.Request) -> httpx.Response:
    return ok({"id": JOB_ID, "status": "completed", "audioUrl": SIGNED_URL, "outputUrl": SIGNED_URL})


def test_download_sends_no_authorization_header() -> None:
    files = storage()
    data = make_client(api, download=files).download(SIGNED_URL)
    assert data == AUDIO
    request = files.last
    assert "authorization" not in request.headers
    assert str(request.url) == SIGNED_URL
    assert request.headers["user-agent"].startswith("echonova-python/")


def test_download_ignores_default_headers_and_auth_hooks() -> None:
    files = storage()
    client = make_client(api, download=files, default_headers={"X-Team": "a"}, auth=lambda: {"X-App": "secret"})
    client.download(SIGNED_URL)
    assert "x-team" not in files.last.headers
    assert "x-app" not in files.last.headers


def test_download_to_a_file(tmp_path: Path) -> None:
    target = tmp_path / "speech.wav"
    result = make_client(api, download=storage()).download(SIGNED_URL, to=target)
    assert result == target
    assert target.read_bytes() == AUDIO
    assert list(tmp_path.iterdir()) == [target]  # the temporary file was renamed into place


def test_download_to_a_directory_keeps_the_link_name(tmp_path: Path) -> None:
    result = make_client(api, download=storage()).download(SIGNED_URL, to=tmp_path)
    assert result == tmp_path / "out.wav"


@pytest.mark.parametrize(
    ("path", "expected"),
    [
        ("..%2F..%2Fpwned.txt", "pwned.txt"),
        ("%2Fetc%2Fx", "x"),
        ("%5C..%5Cx", "x"),
        ("..%5C..%5Cpwned.txt", "pwned.txt"),
        ("%2e%2e", "download"),
        ("%2E", "download"),
        ("a%2F..", "download"),
        ("%2F", "download"),
        ("x%00.wav", "download"),
        ("x%0A.wav", "download"),
        (".npmrc", "download"),
        ("a%2F.env", "download"),
        ("%D8%B5%D9%88%D8%AA.wav", "صوت.wav"),
    ],
)
def test_download_to_a_directory_never_leaves_it(tmp_path: Path, path: str, expected: str) -> None:
    inside = tmp_path / "inside"
    inside.mkdir()
    url = f"https://storage.example.com/tts/{path}?sv=2024&sig=REDACTED-secret-signature"
    result = make_client(api, download=storage()).download(url, to=inside)
    assert result == inside / expected
    assert result.read_bytes() == AUDIO
    assert list(tmp_path.iterdir()) == [inside]
    assert list(inside.iterdir()) == [result]


def test_async_download_to_a_directory_never_leaves_it(tmp_path: Path) -> None:
    inside = tmp_path / "inside"
    inside.mkdir()
    client = make_async_client(api, download=storage())
    result = asyncio.run(client.download("https://storage.example.com/a/..%2F..%2Fpwned.txt?sig=x", to=inside))
    assert result == inside / "pwned.txt"
    assert list(tmp_path.iterdir()) == [inside]


def test_expired_link_is_explained_and_leaves_no_file(tmp_path: Path) -> None:
    files = storage(httpx.Response(403, text="<Error><Code>AuthenticationFailed</Code></Error>"))
    with pytest.raises(DownloadExpiredError) as info:
        make_client(api, download=files).download(SIGNED_URL, to=tmp_path / "x.wav")
    assert info.value.url == "https://storage.example.com/tts/out.wav"
    assert "sig=" not in str(info.value)
    assert list(tmp_path.iterdir()) == []
    assert len(files.requests) == 1


def test_transient_storage_errors_are_retried() -> None:
    time = FakeTime()
    files = storage(httpx.Response(503, text="busy"), httpx.Response(500))
    assert make_client(api, download=files, time=time).download(SIGNED_URL) == AUDIO
    assert len(files.requests) == 3


def test_missing_file_is_not_retried_and_hides_the_body() -> None:
    files = storage(httpx.Response(404, text="<Error>BlobNotFound https://storage.example.com/path?sig=x</Error>"))
    with pytest.raises(NotFoundError) as info:
        make_client(api, download=files).download(SIGNED_URL)
    assert "sig" not in str(info.value)
    assert info.value.raw_body is None
    assert len(files.requests) == 1


class _BrokenStream(httpx.SyncByteStream):
    """Sends some bytes, then the connection resets."""

    def __init__(self, request: httpx.Request) -> None:
        self._request = request

    def __iter__(self) -> Iterator[bytes]:
        yield b"partial"
        raise httpx.ReadError("reset", request=self._request)


def test_a_reset_mid_download_restarts_the_file(tmp_path: Path) -> None:
    attempts: list[int] = []

    class Flaky(httpx.BaseTransport):
        def handle_request(self, request: httpx.Request) -> httpx.Response:
            attempts.append(1)
            if len(attempts) == 1:
                return httpx.Response(200, stream=_BrokenStream(request))
            return httpx.Response(200, content=AUDIO)

    target = tmp_path / "a.wav"
    client = make_client(api, download_http_client=httpx.Client(transport=Flaky()))
    client.download(SIGNED_URL, to=target)
    assert target.read_bytes() == AUDIO
    assert len(attempts) == 2


def test_download_log_lines_have_no_query_string(caplog: pytest.LogCaptureFixture) -> None:
    caplog.set_level(logging.DEBUG, logger="echonova")
    make_client(api, download=storage(httpx.Response(500))).download(SIGNED_URL)
    assert "storage.example.com/tts/out.wav" in caplog.text
    assert "sig=" not in caplog.text
    assert "REDACTED-secret" not in caplog.text


def test_jobs_download_gets_a_fresh_link_first(tmp_path: Path) -> None:
    recorder = Recorder(api)
    files = storage()
    client = make_client(recorder, download=files)
    client.text_to_speech.jobs.download(JOB_ID, to=tmp_path / "a.wav")
    assert recorder.last.url.path == f"/v1/text-to-speech/jobs/{JOB_ID}"
    assert recorder.last.headers["authorization"] == f"Bearer {TEST_KEY}"
    assert "authorization" not in files.last.headers
    assert client.sound_cleaning.jobs.download(JOB_ID) == AUDIO
    assert recorder.last.url.path == f"/v1/sound-cleaning/jobs/{JOB_ID}"


def test_jobs_download_of_an_unfinished_or_failed_job() -> None:
    client = make_client(lambda r: ok({"id": JOB_ID, "status": "processing"}), download=storage())
    with pytest.raises(UsageError, match="no audio yet"):
        client.text_to_speech.jobs.download(JOB_ID)
    client = make_client(lambda r: ok({"id": JOB_ID, "status": "failed", "error": "boom"}), download=storage())
    with pytest.raises(JobFailedError):
        client.sound_cleaning.jobs.download(JOB_ID)
    with pytest.raises(UsageError):
        client.download(None)


def test_async_download(tmp_path: Path) -> None:
    files = storage(httpx.Response(502))
    client = make_async_client(api, download=files)

    async def run() -> None:
        assert await client.download(SIGNED_URL) == AUDIO
        path = await client.text_to_speech.jobs.download(JOB_ID, to=tmp_path / "b.wav")
        assert path.read_bytes() == AUDIO

    asyncio.run(run())
    assert all("authorization" not in r.headers for r in files.requests)


def test_async_expired_link() -> None:
    client = make_async_client(api, download=storage(httpx.Response(403)))
    with pytest.raises(DownloadExpiredError):
        asyncio.run(client.download(SIGNED_URL))


def test_storage_errors_after_retries_are_server_errors() -> None:
    files = storage(httpx.Response(500), httpx.Response(500), httpx.Response(500))
    with pytest.raises(ServerError):
        make_client(api, download=files).download(SIGNED_URL)
    assert len(files.requests) == 3


# --- In a directory, an existing file is replaced only with overwrite=True -------------------------


def test_download_into_a_directory_refuses_to_replace_a_file(tmp_path: Path) -> None:
    existing = tmp_path / "out.wav"  # the link's file name
    existing.write_bytes(b"keep me")
    files = storage()
    with pytest.raises(UsageError, match=r"out\.wav.*overwrite=True"):
        make_client(api, download=files).download(SIGNED_URL, to=tmp_path)
    assert existing.read_bytes() == b"keep me"
    assert list(tmp_path.iterdir()) == [existing]  # no temporary file left
    assert files.requests == []  # refused before anything was sent


def test_download_to_a_file_path_you_name_replaces_it(tmp_path: Path) -> None:
    existing = tmp_path / "speech.wav"
    existing.write_bytes(b"old")
    assert make_client(api, download=storage()).download(SIGNED_URL, to=existing) == existing
    assert existing.read_bytes() == AUDIO
    assert list(tmp_path.iterdir()) == [existing]


def test_download_with_overwrite_replaces_the_file(tmp_path: Path) -> None:
    existing = tmp_path / "out.wav"
    existing.write_bytes(b"old")
    result = make_client(api, download=storage()).download(SIGNED_URL, to=tmp_path, overwrite=True)
    assert result == existing
    assert existing.read_bytes() == AUDIO
    assert list(tmp_path.iterdir()) == [existing]


def test_a_file_that_appears_during_the_download_is_not_replaced(tmp_path: Path) -> None:
    target = tmp_path / "out.wav"

    def racing(request: httpx.Request) -> httpx.Response:
        target.write_bytes(b"written meanwhile")
        return httpx.Response(200, content=AUDIO)

    with pytest.raises(UsageError, match=r"out\.wav"):
        make_client(api, download=racing).download(SIGNED_URL, to=tmp_path)
    assert target.read_bytes() == b"written meanwhile"
    assert list(tmp_path.iterdir()) == [target]


def test_jobs_download_passes_overwrite(tmp_path: Path) -> None:
    target = tmp_path / "out.wav"  # the link's file name
    target.write_bytes(b"old")
    client = make_client(api, download=storage())
    with pytest.raises(UsageError):
        client.text_to_speech.jobs.download(JOB_ID, to=tmp_path)
    assert client.text_to_speech.jobs.download(JOB_ID, to=tmp_path, overwrite=True) == target
    assert client.sound_cleaning.jobs.download(JOB_ID, to=tmp_path, overwrite=True) == target
    assert target.read_bytes() == AUDIO


def test_async_download_refuses_to_replace_a_file(tmp_path: Path) -> None:
    existing = tmp_path / "out.wav"
    existing.write_bytes(b"keep me")
    client = make_async_client(api, download=storage())
    with pytest.raises(UsageError, match="overwrite=True"):
        asyncio.run(client.download(SIGNED_URL, to=tmp_path))
    assert existing.read_bytes() == b"keep me"

    async def run() -> None:
        assert await client.download(SIGNED_URL, to=tmp_path, overwrite=True) == existing
        assert await client.text_to_speech.jobs.download(JOB_ID, to=tmp_path, overwrite=True) == existing

    asyncio.run(run())
    assert existing.read_bytes() == AUDIO


# --- A size cap for downloads into memory -----------------------------------------------------------


class _Chunks:
    """A body of ``count`` chunks of 1 KiB, counting the chunks the client pulls."""

    def __init__(self, count: int = 1024) -> None:
        self.count = count
        self.pulled = 0

    def chunks(self) -> Iterator[bytes]:
        for _ in range(self.count):
            self.pulled += 1
            yield b"x" * 1024

    async def achunks(self) -> Any:
        for chunk in self.chunks():
            yield chunk


def test_default_size_cap_is_64_mib() -> None:
    assert make_client(api)._max_response_bytes == 64 * 1024 * 1024


def test_a_download_into_memory_past_the_cap_stops_and_raises() -> None:
    body = _Chunks()
    files = Recorder(lambda r: httpx.Response(200, content=body.chunks()))
    with pytest.raises(ProtocolError, match="max_response_bytes") as info:
        make_client(api, download=files, max_response_bytes=10_000).download(SIGNED_URL)
    assert info.value.rule == "response_too_large"
    assert "sig=" not in str(info.value)
    assert body.pulled <= 11  # stopped reading at the cap
    assert len(files.requests) == 1  # not retried


def test_a_declared_length_past_the_cap_is_refused_before_reading() -> None:
    body = _Chunks()
    files = storage(httpx.Response(200, content=body.chunks(), headers={"Content-Length": str(1024 * 1024)}))
    with pytest.raises(ProtocolError, match="max_response_bytes"):
        make_client(api, download=files, max_response_bytes=10_000).download(SIGNED_URL)
    assert body.pulled == 0


def test_a_download_to_a_file_is_not_capped(tmp_path: Path) -> None:
    target = tmp_path / "big.wav"
    client = make_client(api, download=storage(), max_response_bytes=1000)
    assert client.download(SIGNED_URL, to=target) == target
    assert target.read_bytes() == AUDIO


def test_async_download_into_memory_past_the_cap() -> None:
    body = _Chunks()
    client = make_async_client(
        api, download=lambda r: httpx.Response(200, content=body.achunks()), max_response_bytes=10_000
    )
    with pytest.raises(ProtocolError, match="max_response_bytes"):
        asyncio.run(client.download(SIGNED_URL))
    assert body.pulled <= 11


# --- A total deadline for downloads -----------------------------------------------------------------


class _Trickle(httpx.SyncByteStream, httpx.AsyncByteStream):
    """A body whose every chunk takes ``seconds`` of the fake clock: always some data, never done."""

    def __init__(self, time: FakeTime, seconds: float) -> None:
        self.time = time
        self.seconds = seconds

    def __iter__(self) -> Iterator[bytes]:
        while True:
            self.time.monotonic += self.seconds
            yield b"x"

    async def __aiter__(self) -> Any:
        for chunk in self:
            yield chunk


def test_default_download_timeout_is_10_minutes() -> None:
    assert make_client(api)._download_timeout == 600.0


def test_a_download_past_its_deadline_is_a_total_timeout_and_leaves_no_file(tmp_path: Path) -> None:
    time = FakeTime()
    files = Recorder(lambda r: httpx.Response(200, stream=_Trickle(time, 30.0)))
    client = make_client(api, download=files, time=time)
    with pytest.raises(APITimeoutError, match="download_timeout") as info:
        client.download(SIGNED_URL, to=tmp_path / "slow.wav")
    assert info.value.kind == "total"
    assert "sig=" not in str(info.value)
    assert 600.0 <= time.monotonic - 1000.0 <= 630.0
    assert list(tmp_path.iterdir()) == []
    assert len(files.requests) == 1  # no retry past the deadline


def test_download_timeout_is_configurable_and_covers_retries(tmp_path: Path) -> None:
    time = FakeTime()
    replies = [httpx.Response(503), httpx.Response(503)]
    files = Recorder(lambda r: replies.pop(0) if replies else httpx.Response(200, stream=_Trickle(time, 1.0)))
    client = make_client(api, download=files, time=time, download_timeout=5.0)
    with pytest.raises(APITimeoutError) as info:
        client.download(SIGNED_URL, to=tmp_path / "slow.wav")
    assert info.value.kind == "total"
    assert time.monotonic - 1000.0 <= 6.0
    assert list(tmp_path.iterdir()) == []


def test_download_timeout_none_turns_the_deadline_off() -> None:
    time = FakeTime()

    def slow(request: httpx.Request) -> httpx.Response:
        time.monotonic += 3600.0
        return httpx.Response(200, content=AUDIO)

    client = make_client(api, download=slow, time=time, download_timeout=None)
    assert client.download(SIGNED_URL) == AUDIO


def test_async_download_past_its_deadline(tmp_path: Path) -> None:
    time = FakeTime()
    client = make_async_client(
        api, download=lambda r: httpx.Response(200, stream=_Trickle(time, 30.0)), time=time, download_timeout=60.0
    )
    with pytest.raises(APITimeoutError) as info:
        asyncio.run(client.download(SIGNED_URL, to=tmp_path / "slow.wav"))
    assert info.value.kind == "total"
    assert list(tmp_path.iterdir()) == []


@pytest.mark.parametrize(
    "options",
    [
        {"max_response_bytes": 0},
        {"max_response_bytes": -1},
        {"max_response_bytes": 1.5},
        {"max_response_bytes": True},
        {"max_response_bytes": None},
        {"download_timeout": 0},
        {"download_timeout": -1.0},
        {"download_timeout": float("inf")},
        {"download_timeout": "600"},
    ],
)
def test_size_cap_and_download_timeout_are_checked(options: dict[str, Any]) -> None:
    name = next(iter(options))
    with pytest.raises(UsageError, match=name):
        make_client(api, **options)
    with pytest.raises(UsageError, match=name):
        make_async_client(api, **options)


def test_with_options_keeps_and_changes_the_size_cap_and_download_timeout() -> None:
    client = make_client(api, max_response_bytes=1000, download_timeout=30.0)
    copy = client.with_options(max_retries=0)
    assert (copy._max_response_bytes, copy._download_timeout) == (1000, 30.0)
    changed = client.with_options(max_response_bytes=2000, download_timeout=None)
    assert (changed._max_response_bytes, changed._download_timeout) == (2000, None)
