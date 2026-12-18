"""Short-lived, single-use stream tokens for browser WebSockets.

Browsers can't set an Authorization header on a WebSocket. A web app that doesn't rely on
cookies first calls POST {prefix}/stream-token with its normal credentials, then opens
wss://.../v1/...stream?access_token=<token> within the token's lifetime (60 s by default).
A token opens one stream: get a new one for each connection. The proxy removes access_token
from the URL before forwarding or logging it.

Format: base64url(user id) "." expiry (Unix seconds) "." nonce (16 random bytes, base64url)
"." base64url(HMAC-SHA256 of the first three). The Express proxy uses the same format, so either
proxy accepts the other's tokens when they share PROXY_STREAM_TOKEN_SECRET.
"""

from __future__ import annotations

import base64
import binascii
import hashlib
import hmac
import re
import secrets
import time

_NONCE = re.compile(r"[A-Za-z0-9_-]{22}")


def _b64(data: bytes) -> str:
    return base64.urlsafe_b64encode(data).rstrip(b"=").decode("ascii")


def _unb64(text: str) -> bytes:
    return base64.urlsafe_b64decode(text + "=" * (-len(text) % 4))


def _sign(secret: bytes, payload: str) -> str:
    return _b64(hmac.new(secret, payload.encode("ascii"), hashlib.sha256).digest())


def mint_stream_token(
    user_id: str, secret: bytes, ttl: int, now: float | None = None, nonce: bytes | None = None
) -> str:
    """nonce is 16 bytes, random unless a test fixes it."""
    expires = int(now if now is not None else time.time()) + ttl
    nonce = nonce if nonce is not None else secrets.token_bytes(16)
    payload = f"{_b64(user_id.encode('utf-8'))}.{expires}.{_b64(nonce)}"
    return f"{payload}.{_sign(secret, payload)}"


def verify_stream_token(token: str, secret: bytes, now: float | None = None) -> str | None:
    """Return the user id, or None when the token is forged, malformed or expired.

    Doesn't use the token up: see StreamTokenLedger.
    """
    parts = token.split(".")
    if len(parts) != 4 or not parts[1].isdigit() or not _NONCE.fullmatch(parts[2]) or len(token) > 512:
        return None
    if not hmac.compare_digest(_sign(secret, ".".join(parts[:3])), parts[3]):
        return None
    if int(parts[1]) <= (now if now is not None else time.time()):
        return None
    try:
        return _unb64(parts[0]).decode("utf-8") or None
    except (binascii.Error, UnicodeDecodeError, ValueError):
        return None


class StreamTokenLedger:
    """The tokens already used, kept until they expire, so each token opens one stream.

    State lives in this process. With several workers or instances, a token could still open one
    stream on each of them within its lifetime: keep the used nonces in a shared store (Redis
    SET NX with the token's expiry) if that matters to you.
    """

    def __init__(self) -> None:
        self.used: dict[str, int] = {}  # nonce -> expiry (Unix seconds)

    def redeem(self, token: str, secret: bytes, now: float | None = None) -> str | None:
        """The user id, the first time a valid token is shown; None when it is forged, malformed,
        expired or already used."""
        now = now if now is not None else time.time()
        user = verify_stream_token(token, secret, now)
        if user is None:
            return None
        _, expiry, nonce, _ = token.split(".")
        if len(self.used) >= 1000:
            self.used = {seen: expires for seen, expires in self.used.items() if expires > now}
        if nonce in self.used:
            return None
        self.used[nonce] = int(expiry)
        return user
