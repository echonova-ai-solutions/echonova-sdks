// Short-lived, single-use stream tokens for browser WebSockets.
//
// Browsers can't set an Authorization header on a WebSocket. A web app that doesn't rely on
// cookies first calls POST {prefix}/stream-token with its normal credentials, then opens
// wss://.../v1/...stream?access_token=<token> within the token's lifetime (60 s by default).
// A token opens one stream: get a new one for each connection. The proxy removes access_token
// from the URL before forwarding or logging it.
//
// Format: base64url(user id) "." expiry (Unix seconds) "." nonce (16 random bytes, base64url)
// "." base64url(HMAC-SHA256 of the first three). The FastAPI proxy uses the same format, so either
// proxy accepts the other's tokens when they share PROXY_STREAM_TOKEN_SECRET.

import { createHmac, randomBytes, timingSafeEqual } from 'node:crypto';

const NONCE = /^[A-Za-z0-9_-]{22}$/;

/**
 * @param {Buffer} secret
 * @param {string} payload
 */
function sign(secret, payload) {
  return createHmac('sha256', secret).update(payload, 'ascii').digest('base64url');
}

/**
 * @param {string} userId
 * @param {Buffer} secret
 * @param {number} ttl seconds
 * @param {number} [now] Unix seconds
 * @param {Buffer} [nonce] 16 bytes; random unless a test fixes it
 */
export function mintStreamToken(userId, secret, ttl, now = Date.now() / 1000, nonce = randomBytes(16)) {
  const user = Buffer.from(userId, 'utf8').toString('base64url');
  const payload = `${user}.${Math.floor(now) + ttl}.${nonce.toString('base64url')}`;
  return `${payload}.${sign(secret, payload)}`;
}

/**
 * The user id, or null when the token is forged, malformed or expired. Doesn't use the token up:
 * see StreamTokenLedger.
 * @param {string} token
 * @param {Buffer} secret
 * @param {number} [now] Unix seconds
 * @returns {string | null}
 */
export function verifyStreamToken(token, secret, now = Date.now() / 1000) {
  const parts = token.split('.');
  if (parts.length !== 4 || !/^\d+$/.test(parts[1]) || !NONCE.test(parts[2]) || token.length > 512) return null;
  const expected = Buffer.from(sign(secret, parts.slice(0, 3).join('.')));
  const given = Buffer.from(parts[3]);
  if (expected.length !== given.length || !timingSafeEqual(expected, given)) return null;
  if (Number(parts[1]) <= now) return null;
  const user = Buffer.from(parts[0], 'base64url').toString('utf8');
  return user || null;
}

/**
 * The tokens already used, kept until they expire, so each token opens one stream.
 *
 * State lives in this process. With several proxy instances, a token could still open one stream
 * on each of them within its lifetime: keep the used nonces in a shared store (Redis SET NX with
 * the token's expiry) if that matters to you.
 */
export class StreamTokenLedger {
  constructor() {
    /** @type {Map<string, number>} nonce -> expiry (Unix seconds) */
    this.used = new Map();
  }

  /**
   * The user id, the first time a valid token is shown; null when it is forged, malformed,
   * expired or already used.
   * @param {string} token
   * @param {Buffer} secret
   * @param {number} [now] Unix seconds
   */
  redeem(token, secret, now = Date.now() / 1000) {
    const user = verifyStreamToken(token, secret, now);
    if (user === null) return null;
    const [, expiry, nonce] = token.split('.');
    if (this.used.size >= 1000) {
      for (const [seen, expires] of this.used) if (expires <= now) this.used.delete(seen);
    }
    if (this.used.has(nonce)) return null;
    this.used.set(nonce, Number(expiry));
    return user;
  }
}
